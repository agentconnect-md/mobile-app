import 'package:agentconnect/core/artifacts/risky_download.dart';
import 'package:flutter_test/flutter_test.dart';

List<RiskyFileKind> _kinds(List<String> paths) => [for (final f in riskyFiles(paths)) f.kind];

// The console's cases (agentconnect `web/src/lib/risky-download.test.ts`).
void main() {
  const named = {
    'setup.exe': RiskyFileKind.program,
    'Setup.MSI': RiskyFileKind.installer,
    'app.apk': RiskyFileKind.installer,
    'run.ps1': RiskyFileKind.script,
    'disk.dmg': RiskyFileKind.diskImage,
    'Invoice.pdf.lnk': RiskyFileKind.shortcut,
    'budget.xlsm': RiskyFileKind.macroOffice,
    'photos.tar.gz': RiskyFileKind.archive,
    'trick.exe. .': RiskyFileKind.program,
    'out/dir/tool.jar': RiskyFileKind.program,
  };
  for (final MapEntry(key: path, value: kind) in named.entries) {
    test('names $path as ${kind.name}', () => expect(_kinds([path]), [kind]));
  }

  test('leaves documents, images and names without an extension alone', () {
    expect(_kinds(['plan.pdf', 'sheet.xlsx', 'logo.svg', 'README', 'exe', 'index.html']), isEmpty);
  });

  test('warns about a script file on its own, not about the scripts of a site', () {
    expect(_kinds(['update.js']), [RiskyFileKind.script]);
    expect(_kinds(['index.html', 'app.js']), isEmpty);
    expect(riskyFiles(['index.html', 'files/setup.exe']), [
      (name: 'setup.exe', extension: 'exe', kind: RiskyFileKind.program),
    ]);
  });
}
