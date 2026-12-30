import 'dart:io';
import 'dart:typed_data';

/// What was put into a CAF file.
typedef CafSound = ({int packets, Duration length});

/// Puts the Opus sound of the Ogg file [from] into a CAF file at [to], as it is: Apple's player reads Opus from CAF,
/// while it gets the length of an Ogg file wrong and can't find a place in it. Works through the file piece by piece
/// and keeps only each packet's size (three hours are about 4 MB). A file cut off at its end is taken up to there.
/// Throws a [FormatException] for anything but one Opus stream. Synchronous: run it in an isolate.
CafSound oggOpusToCaf(File from, File to) {
  final ogg = _Ogg(from.openSync());
  final out = _Out(to.openSync(mode: FileMode.write));
  try {
    final head = ogg.packet();
    if (head == null || head.length < 19 || String.fromCharCodes(head, 0, 8) != 'OpusHead') {
      throw const FormatException('Not an Ogg Opus file');
    }
    final channels = head[9];
    final preSkip = head[10] | head[11] << 8;
    if (channels < 1 || channels > 2 || head[18] != 0) throw const FormatException('More channels than two');
    if (ogg.packet() == null) throw const FormatException('Ogg file without comments');

    // The frames a packet holds and the size of the data are put in at the end.
    out
      ..text('caff')
      ..number(1, 2)
      ..number(0, 2)
      ..text('desc')
      ..number(32, 8)
      ..add((ByteData(8)..setFloat64(0, _rate.toDouble())).buffer.asUint8List())
      ..text('opus')
      ..number(0, 4)
      ..number(0, 4);
    final framesAt = out.length;
    out
      ..number(0, 4)
      ..number(channels, 4)
      ..number(0, 4)
      ..text('data');
    final sizeAt = out.length;
    out
      ..number(0, 8)
      ..number(0, 4);
    final dataAt = out.length;

    final sizes = <int>[];
    // Only filled from the first packet that is not as long as the ones before it.
    List<int>? frames;
    var each = 0;
    var total = 0;
    for (var p = ogg.packet(); p != null; p = ogg.packet()) {
      if (p.isEmpty) continue;
      final n = opusFrames(p);
      if (sizes.isEmpty) each = n;
      if (n != each) frames ??= List.filled(sizes.length, each, growable: true);
      frames?.add(n);
      sizes.add(p.length);
      total += n;
      out.add(p);
    }
    if (sizes.isEmpty) throw const FormatException('Ogg file without sound');

    final dataSize = out.length - dataAt;
    // The last page says where the sound ends, inside the last packet.
    final end = ogg.granule > preSkip && ogg.granule <= total ? ogg.granule : total;
    final valid = end - preSkip;
    if (valid <= 0) throw const FormatException('Ogg file without sound');
    final table = BytesBuilder(copy: false);
    for (var i = 0; i < sizes.length; i++) {
      _varint(table, sizes[i]);
      if (frames != null) _varint(table, frames[i]);
    }
    out
      ..text('pakt')
      ..number(24 + table.length, 8)
      ..number(sizes.length, 8)
      ..number(valid, 8)
      ..number(preSkip, 4)
      ..number(total - end, 4)
      ..add(table.takeBytes())
      ..patch(sizeAt, dataSize + 4, 8)
      ..patch(framesAt, frames == null ? each : 0, 4);
    return (packets: sizes.length, length: Duration(microseconds: valid * 1000000 ~/ _rate));
  } finally {
    ogg.close();
    out.close();
  }
}

/// Opus always counts at 48 kHz.
const _rate = 48000;

/// How many frames an Opus packet holds, from its first bytes (RFC 6716 §3.1).
int opusFrames(Uint8List p) {
  final config = p[0] >> 3;
  final size = switch (config) {
    < 12 => const [480, 960, 1920, 2880][config & 3],
    < 16 => const [480, 960][config & 1],
    _ => const [120, 240, 480, 960][config & 3],
  };
  return size *
      switch (p[0] & 3) {
        0 => 1,
        1 || 2 => 2,
        _ => p.length < 2 ? throw const FormatException('Damaged Opus packet') : p[1] & 0x3f,
      };
}

void _varint(BytesBuilder out, int v) {
  for (var shift = 28; shift > 0; shift -= 7) {
    if (v >> shift != 0) out.addByte(v >> shift & 0x7f | 0x80);
  }
  out.addByte(v & 0x7f);
}

/// The packets of an Ogg file, read a page at a time.
class _Ogg {
  _Ogg(this._file);
  final RandomAccessFile _file;

  /// The place, in frames, the last page read ends at.
  int granule = 0;

  int? _stream;
  Uint8List _body = Uint8List(0);
  Uint8List _lacing = Uint8List(0);
  int _segment = 0;
  int _at = 0;

  /// The next packet, or null at the end of the file.
  Uint8List? packet() {
    BytesBuilder? parts;
    while (true) {
      if (_segment == _lacing.length && !_page()) return null;
      final start = _at;
      var whole = false;
      while (_segment < _lacing.length && !whole) {
        final n = _lacing[_segment++];
        _at += n;
        whole = n < 255;
      }
      final piece = Uint8List.sublistView(_body, start, _at);
      if (whole && parts == null) return piece;
      (parts ??= BytesBuilder()).add(piece);
      if (whole) return parts.takeBytes();
    }
  }

  bool _page() {
    final h = _file.readSync(27);
    if (h.length < 27) return false;
    if (h[0] != 0x4f || h[1] != 0x67 || h[2] != 0x67 || h[3] != 0x53) throw const FormatException('Not an Ogg file');
    final d = ByteData.sublistView(h);
    final stream = d.getUint32(14, Endian.little);
    if ((_stream ??= stream) != stream) throw const FormatException('More than one stream');
    final lacing = _file.readSync(h[26]);
    if (lacing.length < h[26]) return false;
    var size = 0;
    for (final n in lacing) {
      size += n;
    }
    final body = _file.readSync(size);
    if (body.length < size) return false;
    // -1: no packet ends on this page.
    final g = d.getInt64(6, Endian.little);
    if (g >= 0) granule = g;
    _lacing = lacing;
    _body = body;
    _segment = _at = 0;
    return true;
  }

  void close() => _file.closeSync();
}

/// Big-endian numbers and bytes to a file, a piece at a time.
class _Out {
  _Out(this._file);
  final RandomAccessFile _file;
  final _pending = BytesBuilder();
  int _written = 0;

  int get length => _written + _pending.length;

  void add(List<int> bytes) {
    _pending.add(bytes);
    if (_pending.length > 1 << 16) _flush();
  }

  void text(String s) => add(s.codeUnits);
  void number(int v, int bytes) => add(_number(v, bytes));

  void patch(int at, int v, int bytes) {
    _flush();
    _file
      ..setPositionSync(at)
      ..writeFromSync(_number(v, bytes))
      ..setPositionSync(_written);
  }

  static List<int> _number(int v, int bytes) => [for (var i = bytes - 1; i >= 0; i--) v >> (8 * i) & 0xff];

  void _flush() {
    final b = _pending.takeBytes();
    _file.writeFromSync(b);
    _written += b.length;
  }

  void close() {
    _flush();
    _file.closeSync();
  }
}
