import 'dart:convert';

import 'artifact_folders.dart';
import 'artifact_sharing.dart';
import 'models.dart';

// Artifacts (agentconnect `artifacts.md`, `mobile-artifacts.md`): the transcript marker, the CP's DTOs, how an entry
// opens, and paths inside a revision. Ported from the console's `lib/artifact.ts`.

/// The card a publication leaves in a transcript: `[artifact: <id> r<n> "<title>"]`.
class ArtifactMarker {
  const ArtifactMarker({required this.artifactId, required this.revision, required this.title});
  final String artifactId;
  final int revision;
  final String title;

  @override
  bool operator ==(Object other) =>
      other is ArtifactMarker && other.artifactId == artifactId && other.revision == revision && other.title == title;
  @override
  int get hashCode => Object.hash(artifactId, revision, title);
  @override
  String toString() => 'ArtifactMarker($artifactId r$revision)';
}

final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
final _markerRe = RegExp(r'(?:^|\n)\[artifact: ([0-9a-f-]{36}) r([1-9]\d{0,8}) ("(?:[^"\\\n]|\\.)*")\]$');

/// The marker on a text's last line and the caption before it, or null when the text ends in none (the protocol's
/// `parseArtifactMarker`: the title is a JSON string).
({String caption, ArtifactMarker artifact})? parseArtifactMarker(String text) {
  if (!text.contains('[artifact: ')) return null;
  final m = _markerRe.firstMatch(text);
  if (m == null) return null;
  final id = m.group(1)!;
  if (!_uuid.hasMatch(id)) return null;
  final Object? title;
  try {
    title = jsonDecode(m.group(3)!);
  } on FormatException {
    return null;
  }
  if (title is! String) return null;
  final whole = m.group(0)!;
  return (
    caption: text.substring(0, text.length - whole.length),
    artifact: ArtifactMarker(artifactId: id, revision: int.parse(m.group(2)!), title: title),
  );
}

/// Whether a string has the shape of an artifact id.
bool isArtifactId(String value) => _uuid.hasMatch(value);

/// The revision a `?revision=` value asks for, or null when it names none.
int? requestedRevision(String? value) {
  if (value == null || !RegExp(r'^[1-9]\d{0,8}$').hasMatch(value)) return null;
  return int.parse(value);
}

/// How an entry opens (artifacts.md §9), which also picks the card's icon.
enum ArtifactKind { page, document, slides, spreadsheet, image, pdf, code, other }

/// The document, deck and table formats the console's viewers open.
enum OfficeFormat { docx, pptx, xlsx, xls, ods, csv, tsv }

const _textTypes = {
  'application/json',
  'application/ld+json',
  'application/xml',
  'application/javascript',
  'application/ecmascript',
  'application/typescript',
  'application/x-sh',
  'application/x-yaml',
  'application/yaml',
  'application/toml',
  'application/sql',
  'application/x-ndjson',
};
final _markdownName = RegExp(r'\.(md|markdown)$', caseSensitive: false);
final _officeFormats = <OfficeFormat, (String, RegExp)>{
  OfficeFormat.docx: (
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    RegExp(r'\.docx$', caseSensitive: false),
  ),
  OfficeFormat.pptx: (
    'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    RegExp(r'\.pptx$', caseSensitive: false),
  ),
  OfficeFormat.xlsx: (
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    RegExp(r'\.xlsx$', caseSensitive: false),
  ),
  OfficeFormat.xls: ('application/vnd.ms-excel', RegExp(r'\.xls$', caseSensitive: false)),
  OfficeFormat.ods: ('application/vnd.oasis.opendocument.spreadsheet', RegExp(r'\.ods$', caseSensitive: false)),
  OfficeFormat.csv: ('text/csv', RegExp(r'\.csv$', caseSensitive: false)),
  OfficeFormat.tsv: ('text/tab-separated-values', RegExp(r'\.tsv$', caseSensitive: false)),
};

/// The types a publisher gives a file it does not know, where the name decides.
const _genericTypes = {'', 'application/octet-stream', 'application/zip'};

String bareMediaType(String mediaType) => mediaType.toLowerCase().split(';').first.trim();

/// Which office or delimited format an entry is, by its media type or, under a generic one, its name.
OfficeFormat? officeFormat(String mediaType, String path) {
  final type = bareMediaType(mediaType);
  final generic = _genericTypes.contains(type);
  for (final e in _officeFormats.entries) {
    final (formatType, ext) = e.value;
    if (type == formatType || (generic && ext.hasMatch(path))) return e.key;
  }
  return null;
}

ArtifactKind artifactKind(String mediaType, String path) {
  final type = bareMediaType(mediaType);
  if (type == 'text/html' || type == 'application/xhtml+xml') return ArtifactKind.page;
  if (type == 'text/markdown' || type == 'text/x-markdown' || _markdownName.hasMatch(path)) {
    return ArtifactKind.document;
  }
  final office = officeFormat(type, path);
  if (office != null) {
    return switch (office) {
      OfficeFormat.docx => ArtifactKind.document,
      OfficeFormat.pptx => ArtifactKind.slides,
      _ => ArtifactKind.spreadsheet,
    };
  }
  if (type.startsWith('image/')) return ArtifactKind.image;
  if (type == 'application/pdf') return ArtifactKind.pdf;
  if (type.startsWith('text/') || _textTypes.contains(type) || type.endsWith('+json') || type.endsWith('+xml')) {
    return ArtifactKind.code;
  }
  return ArtifactKind.other;
}

/// How the app draws an entry: the console's kinds split by what renders natively.
enum ArtifactRender { markdown, image, svg, pdf, text, csv, docx, web, other }

ArtifactRender artifactRender(String mediaType, String path) {
  final type = bareMediaType(mediaType);
  if (type == 'image/svg+xml') return ArtifactRender.svg;
  final office = officeFormat(type, path);
  if (office == OfficeFormat.csv || office == OfficeFormat.tsv) return ArtifactRender.csv;
  if (office == OfficeFormat.docx) return ArtifactRender.docx;
  return switch (artifactKind(mediaType, path)) {
    ArtifactKind.page => ArtifactRender.web,
    ArtifactKind.document => office == null ? ArtifactRender.markdown : ArtifactRender.web,
    ArtifactKind.slides || ArtifactKind.spreadsheet => ArtifactRender.web,
    ArtifactKind.image => ArtifactRender.image,
    ArtifactKind.pdf => ArtifactRender.pdf,
    ArtifactKind.code => ArtifactRender.text,
    ArtifactKind.other => ArtifactRender.other,
  };
}

/// The last segment of a manifest path, the name a single-file download saves under.
String artifactFileName(String path) {
  final last = path.split('/').last;
  return last.isEmpty ? path : last;
}

/// A reference inside an entry resolved to a manifest path beside it, or null for an absolute, external or
/// escaping one (the console's `resolveArtifactRef`).
String? resolveArtifactRef(String entry, String ref) {
  final bare = ref.split(RegExp(r'[?#]')).first;
  if (bare.isEmpty ||
      bare.startsWith('/') ||
      bare.startsWith(r'\') ||
      RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(bare)) {
    return null;
  }
  final String decoded;
  try {
    decoded = Uri.decodeComponent(bare);
  } on ArgumentError {
    return null;
  } on FormatException {
    return null;
  }
  final segments = entry.split('/')..removeLast();
  for (final s in decoded.split('/')) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (segments.isEmpty) return null;
      segments.removeLast();
    } else {
      segments.add(s);
    }
  }
  return segments.isEmpty ? null : segments.join('/');
}

int _int(dynamic v) => v is num && v.isFinite ? v.round() : 0;

/// One revision's file, as the manifest lists it.
class ArtifactFile {
  const ArtifactFile({required this.path, required this.bytes, required this.mediaType, this.sha256 = ''});
  final String path;
  final String sha256;
  final int bytes;
  final String mediaType;

  static ArtifactFile? fromJson(dynamic j) {
    final m = asMap(j);
    final path = asStr(m['path']);
    if (path == null || path.isEmpty) return null;
    return ArtifactFile(
      path: path,
      sha256: asStr(m['sha256']) ?? '',
      bytes: _int(m['bytes']),
      mediaType: asStr(m['mediaType']) ?? 'application/octet-stream',
    );
  }
}

/// A ready revision: entry, size and the agent that produced it.
class ArtifactRevisionSummary {
  const ArtifactRevisionSummary({
    required this.number,
    required this.entry,
    required this.entryMediaType,
    this.fileCount = 1,
    this.totalBytes = 0,
    this.agentId,
    this.agentName,
    this.sessionId,
    this.createdAt,
  });
  final int number;
  final String entry;
  final String entryMediaType;
  final int fileCount;
  final int totalBytes;
  final String? agentId;
  final String? agentName;

  /// Null for revision 1 of a fork made at the click, which no session published.
  final String? sessionId;
  final DateTime? createdAt;

  /// A file a person uploaded, whose name [agentName] then is (artifacts.md §5.3).
  bool get uploaded => agentId == null && agentName != null;

  ArtifactKind get kind => artifactKind(entryMediaType, entry);
  ArtifactRender get render => artifactRender(entryMediaType, entry);

  static ArtifactRevisionSummary? fromJson(dynamic j) {
    final m = asMap(j);
    final n = _int(m['number']);
    final entry = asStr(m['entry']);
    if (n < 1 || entry == null) return null;
    final by = asMap(m['producedBy']);
    return ArtifactRevisionSummary(
      number: n,
      entry: entry,
      entryMediaType: asStr(m['entryMediaType']) ?? 'application/octet-stream',
      fileCount: _int(m['fileCount']),
      totalBytes: _int(m['totalBytes']),
      agentId: asStr(by['agentId']),
      agentName: asStr(by['name']),
      sessionId: asStr(m['producedInSessionId']),
      createdAt: asDate(m['createdAt']),
    );
  }
}

/// The Open session or Fork verdict for the caller on the latest revision (D49).
class ArtifactEdit {
  const ArtifactEdit({this.action = 'none', this.reason, this.agentId, this.sessionId, this.conversationId});
  final String action;
  final String? reason;
  final String? agentId;
  final String? sessionId;
  final String? conversationId;

  static ArtifactEdit fromJson(dynamic j) {
    final m = asMap(j);
    final s = asMap(m['session']);
    final action = asStr(m['action']);
    return ArtifactEdit(
      action: const {'edit', 'fork', 'none'}.contains(action) ? action! : 'none',
      reason: asStr(m['reason']),
      agentId: asStr(m['agentId']),
      sessionId: asStr(s['id']),
      conversationId: asStr(s['conversationId']),
    );
  }
}

/// What the caller may do (artifacts.md §6.3); only some routes send it.
class ArtifactPermissions {
  const ArtifactPermissions({
    this.rename = false,
    this.changeAudience = false,
    this.sharePublic = false,
    this.revokeShares = false,
    this.share,
    this.transferOwnership,
    this.delete,
    this.moderateLinks,
    this.restore,
  });
  final bool rename, changeAudience, sharePublic, revokeShares;

  /// Change People with access and general access.
  final bool? share;
  final bool? transferOwnership;
  final bool? delete;

  /// Turn links off and reset them.
  final bool? moderateLinks;

  /// Restore an earlier revision (D46). Older servers omit this permission.
  final bool? restore;

  static ArtifactPermissions? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    bool? opt(String k) => m[k] is bool ? m[k] as bool : null;
    return ArtifactPermissions(
      rename: m['rename'] == true,
      changeAudience: m['changeAudience'] == true,
      sharePublic: m['sharePublic'] == true,
      revokeShares: m['revokeShares'] == true,
      share: opt('share'),
      transferOwnership: opt('transferOwnership'),
      delete: opt('delete'),
      moderateLinks: opt('moderateLinks'),
      restore: opt('restore'),
    );
  }
}

/// `GET /artifacts/:id` (with every kept revision, newest first) or a row of a session's list (with its latest).
class Artifact {
  const Artifact({
    required this.id,
    required this.title,
    required this.latestRevision,
    this.visibility = 'private',
    this.ownerName,
    this.viewerIsOwner = false,
    this.originSessionId,
    this.forkedFromId,
    this.forkedFromTitle,
    this.createdAt,
    this.updatedAt,
    this.edit = const ArtifactEdit(),
    this.permissions,
    this.role,
    this.sharing,
    this.folder,
    this.revisions,
    this.latest,
    this.listedKind,
    this.sharedAny = false,
    this.sharedPublic = false,
    this.json,
  });

  /// The body it was read from, which the saved copy of a revision keeps (mobile-artifacts.md phase 4).
  final Map<String, dynamic>? json;
  final String id;
  final String title;
  final int latestRevision;

  /// `private`, `org`, `external` or `editors`.
  final String visibility;
  final String? ownerName;
  final bool viewerIsOwner;
  final String? originSessionId;
  final String? forkedFromId;

  /// The fork source's title, only when the caller can view it.
  final String? forkedFromTitle;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final ArtifactEdit edit;
  final ArtifactPermissions? permissions;

  /// The caller's role, `owner`, `editor` or `viewer`; null from a CP before the sharing model.
  final String? role;

  /// The owner, People with access and general access (§6.4); null from a CP before the sharing model, where the
  /// old share sheet and the private / organization switch stay.
  final ArtifactSharing? sharing;

  /// The folder it is in, when the caller can view that folder (agentconnect `artifacts.md` §15); null outside a
  /// folder and from a CP before folders. Only the share panel reads it, for the access its folders give.
  final ArtifactFolderRef? folder;

  /// Every kept ready revision, newest first; null for a list row.
  final List<ArtifactRevisionSummary>? revisions;

  /// The latest ready revision of a list row.
  final ArtifactRevisionSummary? latest;

  /// An Artifacts page row: how the latest entry opens, as the CP says (a kind it adds later reads as `other`).
  final ArtifactKind? listedKind;

  /// An Artifacts page row: whether it has an active share, and an active `public` one.
  final bool sharedAny;
  final bool sharedPublic;

  /// The meeting whose notes this is (`notesSource`, kind `meeting`); null for anything else and from an older CP.
  /// Meeting notes are read-only here.
  String? get meetingId {
    final source = asMap(json?['notesSource']);
    return source['kind'] == 'meeting' ? asStr(source['meetingId']) : null;
  }

  /// The origin session still exists and the caller can view it.
  bool get originSessionVisible => originSessionId != null && json?['originSessionVisible'] == true;

  /// How the newest revision opens: the CP's kind for a page row, else derived from the entry.
  ArtifactKind? get kind => listedKind ?? newest?.kind;

  /// The newest revision known here.
  ArtifactRevisionSummary? get newest => latest ?? revisions?.firstOrNull;

  /// This artifact as a change answered it, with what only [old] knew: a list row's kind, latest and shares, a read's revisions.
  Artifact keeping(Artifact old) {
    final row = listedKind != null;
    return Artifact(
      id: id,
      title: title,
      latestRevision: latestRevision,
      visibility: visibility,
      ownerName: ownerName,
      viewerIsOwner: viewerIsOwner,
      originSessionId: originSessionId,
      forkedFromId: forkedFromId,
      forkedFromTitle: forkedFromTitle,
      createdAt: createdAt,
      updatedAt: updatedAt,
      edit: edit,
      permissions: permissions ?? old.permissions,
      role: role ?? old.role,
      sharing: sharing ?? old.sharing,
      folder: sharing != null ? folder : old.folder,
      revisions: revisions ?? old.revisions,
      latest: latest ?? (latestRevision == old.latestRevision ? old.latest : null),
      listedKind: listedKind ?? (latestRevision == old.latestRevision ? old.listedKind : null),
      sharedAny: row ? sharedAny : old.sharedAny,
      sharedPublic: row ? sharedPublic : old.sharedPublic,
      json: json,
    );
  }

  ArtifactRevisionSummary? revision(int n) =>
      revisions?.where((r) => r.number == n).firstOrNull ?? (latest?.number == n ? latest : null);

  static Artifact? fromJson(dynamic j) {
    final m = asMap(j);
    final id = asStr(m['id']);
    if (id == null || id.isEmpty) return null;
    final owner = asMap(m['owner']);
    final revs = m['revisions'] is List
        ? asList(m['revisions']).map(ArtifactRevisionSummary.fromJson).whereType<ArtifactRevisionSummary>().toList()
        : null;
    return Artifact(
      id: id,
      title: asStr(m['title']) ?? '',
      latestRevision: _int(m['latestRevision']),
      visibility: asStr(asMap(m['audience'])['visibility']) ?? 'private',
      ownerName: asStr(owner['displayName']) ?? asStr(owner['email']),
      viewerIsOwner: m['viewerIsOwner'] == true,
      originSessionId: asStr(m['originSessionId']),
      forkedFromId: asStr(asMap(m['forkedFrom'])['artifactId']),
      forkedFromTitle: asStr(asMap(m['forkedFrom'])['title']),
      createdAt: asDate(m['createdAt']),
      updatedAt: asDate(m['updatedAt']),
      edit: ArtifactEdit.fromJson(m['edit']),
      permissions: ArtifactPermissions.fromJson(m['permissions']),
      role: const {'owner', 'editor', 'viewer'}.contains(m['role']) ? m['role'] as String : null,
      sharing: ArtifactSharing.fromJson(m['sharing']),
      folder: ArtifactFolderRef.fromJson(m['folder']),
      revisions: revs,
      latest: ArtifactRevisionSummary.fromJson(m['latest']),
      listedKind: m['kind'] is String
          ? ArtifactKind.values.where((k) => k.name == m['kind']).firstOrNull ?? ArtifactKind.other
          : null,
      sharedAny: asMap(m['shared'])['any'] == true,
      sharedPublic: asMap(m['shared'])['public'] == true,
      json: m,
    );
  }
}

/// The artifact with its kept revisions and the revision number created by this restore.
class ArtifactRestore {
  const ArtifactRestore({required this.artifact, required this.restoredRevision});
  final Artifact artifact;
  final int restoredRevision;

  static ArtifactRestore? fromJson(dynamic json) {
    final artifact = Artifact.fromJson(json);
    final number = asMap(json)['restoredRevision'];
    if (artifact == null || number is! int || number <= 0 || number > artifact.latestRevision) return null;
    return ArtifactRestore(artifact: artifact, restoredRevision: number);
  }
}

/// `createArtifactFork`'s answer: the fork as `getArtifact` reads it, its console path and the agent to chat with.
class ArtifactFork {
  const ArtifactFork({required this.artifact, required this.agentId, required this.linkPath});
  final Artifact artifact;
  final String agentId;
  final String linkPath;

  static ArtifactFork? fromJson(dynamic j) {
    final a = Artifact.fromJson(j);
    final m = asMap(j);
    final agentId = asStr(m['agentId']);
    if (a == null || agentId == null || agentId.isEmpty) return null;
    return ArtifactFork(artifact: a, agentId: agentId, linkPath: asStr(m['linkPath']) ?? '');
  }
}

/// A page of a session's artifacts, most recently updated first; it may hold fewer than asked for while
/// [nextCursor] names more.
class ArtifactPage {
  const ArtifactPage(this.artifacts, this.nextCursor);
  final List<Artifact> artifacts;
  final String? nextCursor;

  static ArtifactPage fromJson(dynamic j) {
    final m = asMap(j);
    return ArtifactPage(
      asList(m['artifacts']).map(Artifact.fromJson).whereType<Artifact>().toList(),
      asStr(m['nextCursor']),
    );
  }
}

/// Which artifacts the Artifacts page lists: every one the caller can view, wherever it is kept, their own, or what
/// others shared with them. The console's `place=all` is another list: it leaves out what is inside the caller's own
/// folders, which this app can't open.
enum ArtifactPlace { all, mine, shared }

/// The Artifacts page's place and filters (`listArtifacts`): one kind, and only those with an active `public` share.
class ArtifactFilters {
  const ArtifactFilters({this.place = ArtifactPlace.all, this.kind, this.publiclyShared = false});
  final ArtifactPlace place;
  final ArtifactKind? kind;
  final bool publiclyShared;

  /// Whether something narrows the place.
  bool get any => kind != null || publiclyShared;

  ArtifactFilters copyWith({ArtifactPlace? place, ArtifactKind? Function()? kind, bool? publiclyShared}) => ArtifactFilters(
        place: place ?? this.place,
        kind: kind == null ? this.kind : kind(),
        publiclyShared: publiclyShared ?? this.publiclyShared,
      );

  Map<String, String?> get query => {
        // `scope` for Mine, which servers without places know too.
        'scope': place == ArtifactPlace.mine ? 'mine' : null,
        'place': place == ArtifactPlace.shared ? 'shared' : null,
        'type': kind?.name,
        'publiclyShared': publiclyShared ? 'true' : null,
      };

  @override
  bool operator ==(Object other) =>
      other is ArtifactFilters && other.place == place && other.kind == kind && other.publiclyShared == publiclyShared;
  @override
  int get hashCode => Object.hash(place, kind, publiclyShared);
}

/// `GET /artifacts/:id/revisions/:n`: one ready revision with its manifest.
class ArtifactRevision {
  const ArtifactRevision({
    required this.summary,
    required this.latestRevision,
    required this.files,
    this.manifest,
    this.json,
  });

  /// The body it was read from, which the saved copy keeps.
  final Map<String, dynamic>? json;
  final ArtifactRevisionSummary summary;
  final int latestRevision;
  final List<ArtifactFile> files;

  /// The manifest as the CP sent it, which the artifact host page receives unchanged.
  final Map<String, dynamic>? manifest;

  String get entry => summary.entry;
  ArtifactFile? file(String path) => files.where((f) => f.path == path).firstOrNull;
  ArtifactFile? get entryFile => file(entry);
  ArtifactRender get render => artifactRender(entryFile?.mediaType ?? summary.entryMediaType, entry);

  static ArtifactRevision? fromJson(dynamic j) {
    final m = asMap(j);
    final s = ArtifactRevisionSummary.fromJson(m);
    if (s == null) return null;
    final manifest = asMap(m['manifest']);
    final entry = asStr(manifest['entry']);
    return ArtifactRevision(
      summary: entry == null || entry == s.entry
          ? s
          : ArtifactRevisionSummary(
              number: s.number,
              entry: entry,
              entryMediaType: s.entryMediaType,
              fileCount: s.fileCount,
              totalBytes: s.totalBytes,
              agentId: s.agentId,
              agentName: s.agentName,
              sessionId: s.sessionId,
              createdAt: s.createdAt,
            ),
      latestRevision: _int(m['latestRevision']),
      files: asList(manifest['files']).map(ArtifactFile.fromJson).whereType<ArtifactFile>().toList(),
      manifest: m['manifest'] is Map ? manifest : null,
      json: m,
    );
  }
}

/// A short-lived GET for one file, signed as an `octet-stream` attachment (30 minutes by default).
class ArtifactFileUrl {
  const ArtifactFileUrl({required this.file, required this.url, this.expiresAt});
  final ArtifactFile file;
  final Uri url;
  final DateTime? expiresAt;

  /// Expired, or about to: sign again before using it.
  bool stale(DateTime now) => expiresAt != null && now.isAfter(expiresAt!.subtract(const Duration(minutes: 1)));

  static ArtifactFileUrl? fromJson(dynamic j) {
    final m = asMap(j);
    final f = ArtifactFile.fromJson(m);
    final url = Uri.tryParse(asStr(m['url']) ?? '');
    if (f == null || url == null || !url.hasScheme) return null;
    return ArtifactFileUrl(file: f, url: url, expiresAt: asDate(m['expiresAt']));
  }
}

/// Whether a `generalAccess` lets anyone with the link in.
bool artifactOpenToAnyone(Object? generalAccess) => generalAccess is Map && generalAccess['tier'] == 'link';

/// `createArtifactUpload`'s answer: the one PUT to make, or none once the key has already finished.
class ArtifactUploadGrant {
  const ArtifactUploadGrant({required this.artifactId, required this.public, this.url, this.headers = const {}});
  final String artifactId;
  final bool public;

  /// Presigned: holds a signature, never log it.
  final String? url;
  final Map<String, String> headers;

  static ArtifactUploadGrant? fromJson(dynamic j) {
    if (j is! Map || j['artifactId'] is! String) return null;
    final id = j['artifactId'] as String;
    final public = artifactOpenToAnyone(j['generalAccess']);
    if (j['state'] == 'ready') return ArtifactUploadGrant(artifactId: id, public: public);
    final u = j['upload'];
    if (u is! Map || u['url'] is! String) return null;
    final h = u['headers'];
    return ArtifactUploadGrant(artifactId: id, public: public, url: u['url'] as String, headers: {
      if (h is Map)
        for (final e in h.entries)
          if (e.key is String && e.value is String) e.key as String: e.value as String,
    });
  }
}

/// The CP's refusal on a deployment that does not offer artifacts, told apart from a 404 by its code.
const artifactsNotEnabled = 'ARTIFACTS_NOT_ENABLED';

/// The deployment's public runtime configuration (`GET /runtime-config`), the parts the app reads.
class RuntimeConfig {
  const RuntimeConfig({
    this.fileTransfer,
    this.artifactsEnabled = false,
    this.artifactsContentDomain,
    this.artifactsMobileHost,
    this.computerAppVideo = false,
    this.meetingsEnabled = false,
  });
  final FileTransferConfig? fileTransfer;

  /// The deployment lets the app play a Computer's video (`computerViewer.appVideo`); false or absent keeps screenshots.
  final bool computerAppVideo;

  /// Whether the deployment runs the meeting notetaker (`meetingService.enabled`); absent on older servers.
  final bool meetingsEnabled;

  /// Whether the deployment offers artifacts (a transfer bucket and a content domain); absent on older servers.
  final bool artifactsEnabled;
  final String? artifactsContentDomain;

  /// The console page the artifact web view loads and its bridge version; absent on consoles without one.
  final ArtifactMobileHost? artifactsMobileHost;

  static RuntimeConfig fromJson(dynamic j) {
    final m = asMap(j);
    final a = asMap(m['artifacts']);
    return RuntimeConfig(
      fileTransfer: FileTransferConfig.fromJson(m['fileTransfer']),
      artifactsEnabled: a['enabled'] == true,
      artifactsContentDomain: asStr(a['contentDomain']),
      artifactsMobileHost: ArtifactMobileHost.fromJson(a['mobileHost']),
      computerAppVideo: asMap(m['computerViewer'])['appVideo'] == true,
      meetingsEnabled: asMap(m['meetingService'])['enabled'] == true,
    );
  }
}

/// runtime-config's `artifacts.mobileHost`: where the console serves the host page and which bridge it speaks.
class ArtifactMobileHost {
  const ArtifactMobileHost({required this.path, required this.version});
  final String path;
  final int version;

  static ArtifactMobileHost? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = asMap(j);
    final path = asStr(m['path']);
    final version = m['version'];
    if (path == null || version is! int) return null;
    return ArtifactMobileHost(path: path, version: version);
  }
}

/// The revision a viewer shows for an asked one: that revision while kept, else the newest kept, with the asked
/// one as `missing` (the console's `shownRevision`).
({int shown, int? missing}) shownRevision(Artifact a, int? asked) {
  final revs = a.revisions ?? [?a.latest];
  if (asked != null && revs.any((r) => r.number == asked)) return (shown: asked, missing: null);
  final shown = revs.firstOrNull?.number ?? a.latestRevision;
  return (shown: shown, missing: asked);
}
