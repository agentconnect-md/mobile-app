import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:agentconnect/core/meetings/ogg_caf.dart';
import 'package:flutter_test/flutter_test.dart';

/// An Ogg file from its packets, as a recorder writes one: [perPage] packets a page, the last page at [end] frames.
Uint8List ogg(List<List<int>> packets, {int preSkip = 312, int channels = 1, int perPage = 50, int? end, int frames = 960}) {
  final out = BytesBuilder();
  var seq = 0;
  void page(int type, int granule, List<List<int>> packets) {
    final lacing = <int>[
      for (final p in packets) ...[for (var n = p.length; n >= 255; n -= 255) 255, p.length % 255],
    ];
    final head = ByteData(27)
      ..setUint32(0, 0x4f676753)
      ..setUint8(5, type)
      ..setInt64(6, granule, Endian.little)
      ..setUint32(14, 7, Endian.little)
      ..setUint32(18, seq++, Endian.little)
      ..setUint8(26, lacing.length);
    out
      ..add(head.buffer.asUint8List())
      ..add(lacing);
    packets.forEach(out.add);
  }

  page(2, 0, [
    [...'OpusHead'.codeUnits, 1, channels, preSkip & 255, preSkip >> 8, 0x80, 0xbb, 0, 0, 0, 0, 0],
  ]);
  page(0, 0, [
    [...'OpusTags'.codeUnits, 0, 0, 0, 0, 0, 0, 0, 0],
  ]);
  for (var i = 0; i < packets.length; i += perPage) {
    final last = min(i + perPage, packets.length);
    page(last == packets.length ? 4 : 0, last == packets.length && end != null ? end : last * frames, packets.sublist(i, last));
  }
  return out.toBytes();
}

typedef Caf = ({int framesPerPacket, int channels, Uint8List data, int packets, int valid, int priming, int rest, List<int> table});

Caf readCaf(Uint8List b) {
  final d = ByteData.sublistView(b);
  expect(String.fromCharCodes(b, 0, 4), 'caff');
  final chunks = <String, (int, int)>{};
  for (var at = 8; at < b.length;) {
    final size = d.getInt64(at + 4);
    chunks[String.fromCharCodes(b, at, at + 4)] = (at + 12, size);
    at += 12 + size;
  }
  expect(chunks.keys, ['desc', 'data', 'pakt']);
  final desc = chunks['desc']!.$1;
  expect(d.getFloat64(desc), 48000);
  expect(String.fromCharCodes(b, desc + 8, desc + 12), 'opus');
  final (data, size) = chunks['data']!;
  final (pakt, length) = chunks['pakt']!;
  final table = <int>[];
  var v = 0;
  for (final x in b.sublist(pakt + 24, pakt + length)) {
    v = v << 7 | x & 0x7f;
    if (x & 0x80 == 0) {
      table.add(v);
      v = 0;
    }
  }
  return (
    framesPerPacket: d.getUint32(desc + 20),
    channels: d.getUint32(desc + 24),
    data: Uint8List.sublistView(b, data + 4, data + size),
    packets: d.getInt64(pakt),
    valid: d.getInt64(pakt + 8),
    priming: d.getInt32(pakt + 16),
    rest: d.getInt32(pakt + 20),
    table: table,
  );
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ogg-caf-'));
  tearDown(() => dir.deleteSync(recursive: true));

  (CafSound, Caf) convert(Uint8List bytes) {
    final from = File('${dir.path}/a.ogg')..writeAsBytesSync(bytes);
    final to = File('${dir.path}/a.caf');
    final sound = oggOpusToCaf(from, to);
    return (sound, readCaf(to.readAsBytesSync()));
  }

  // 20 ms of sound; the first byte says how long a packet is.
  final random = Random(1);
  List<int> packet(int length, {int toc = 0x78}) => [toc, for (var i = 1; i < length; i++) random.nextInt(256)];

  test('every packet is kept as it is, with its size and where the sound begins and ends', () {
    final packets = [for (var i = 0; i < 170; i++) packet(1 + i * 5)];
    final (sound, caf) = convert(ogg(packets, end: 170 * 960 - 100));
    expect(caf.framesPerPacket, 960);
    expect(caf.channels, 1);
    expect(caf.packets, 170);
    expect(caf.table, [for (final p in packets) p.length]);
    expect(caf.data, [for (final p in packets) ...p]);
    expect((caf.priming, caf.rest), (312, 100));
    expect(caf.valid, 170 * 960 - 312 - 100);
    expect(sound.length, Duration(microseconds: caf.valid * 1000000 ~/ 48000));
  });

  test('packets of other lengths carry their own', () {
    // 20 ms, 20 ms, 60 ms (three frames in one packet).
    final (_, caf) = convert(ogg([packet(40), packet(50), [0x7b, 3, 1, 2, 3]], end: 5 * 960, frames: 960));
    expect(caf.framesPerPacket, 0);
    expect(caf.table, [40, 960, 50, 960, 5, 2880]);
    expect(caf.valid, 5 * 960 - 312);
  });

  test('a file cut off in the middle of a page plays up to there', () {
    final packets = [for (var i = 0; i < 100; i++) packet(100)];
    final whole = ogg(packets);
    final (_, caf) = convert(Uint8List.sublistView(whole, 0, whole.length - 300));
    expect(caf.packets, 50);
    expect(caf.valid, 50 * 960 - 312);
  });

  test('anything else is refused', () {
    for (final bytes in [
      Uint8List(0),
      Uint8List.fromList('<html>not a recording</html>'.codeUnits),
      ogg([]),
      ogg([packet(10)], channels: 6),
    ]) {
      expect(() => convert(bytes), throwsFormatException);
    }
  });

  test('a packet says how long it is', () {
    int frames(List<int> p) => opusFrames(Uint8List.fromList(p));
    expect(frames([0x78]), 960);
    expect(frames([0x79]), 1920);
    expect(frames([0x18]), 2880);
    expect(frames([0x80]), 120);
    expect(frames([0xfb, 0x02]), 1920);
    expect(() => frames([0x7b]), throwsFormatException);
  });

  test('three hours take little memory', () {
    // 540,000 packets of 240 bytes: 130 MB, written a page at a time. Holding it would go past the limit, which
    // leaves room for garbage a busy machine collects late (up to 73 MB seen).
    final from = File('${dir.path}/long.ogg');
    final head = ogg([]);
    final body = Uint8List.sublistView(ogg([for (var i = 0; i < 50; i++) packet(240)]), head.length);
    final out = from.openSync(mode: FileMode.write)..writeFromSync(head);
    for (var i = 0; i < 10800; i++) {
      out.writeFromSync(body);
    }
    out.closeSync();
    expect(from.lengthSync(), greaterThan(120 << 20));
    final before = ProcessInfo.maxRss;
    final sound = oggOpusToCaf(from, File('${dir.path}/long.caf'));
    expect(sound.packets, 540000);
    expect(ProcessInfo.maxRss - before, lessThan(110 << 20));
  });
}
