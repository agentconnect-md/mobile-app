import '../api/artifacts.dart';

/// Which files of a shared artifact a reader is warned about before saving them (artifacts.md §8.5): the ones that can
/// run or unpack something. Ported from the console's `lib/risky-download.ts`; the names are read, nothing is scanned.
enum RiskyFileKind { program, installer, script, diskImage, shortcut, macroOffice, archive }

const _extensions = {
  RiskyFileKind.program: 'exe com scr pif cpl dll sys xll jar jnlp gadget app elf run bin crx xpi',
  RiskyFileKind.installer:
      'msi msp mst msix msixbundle appx appxbundle appinstaller application apk ipa deb rpm pkg mpkg flatpak snap appimage',
  RiskyFileKind.script:
      'bat cmd ps1 psm1 ps1xml psc1 vb vbs vbe jse ws wsf wsc wsh hta sct chm reg msc sh bash zsh ksh csh fish command tool '
          'py pyw pyz rb pl php lua scpt scptd applescript workflow action',
  RiskyFileKind.diskImage: 'iso img dmg vhd vhdx vmdk toast sparseimage',
  RiskyFileKind.shortcut:
      'lnk url webloc inetloc fileloc desktop scf library-ms search-ms searchconnector-ms settingcontent-ms appref-ms theme '
          'themepack website mobileconfig',
  RiskyFileKind.macroOffice: 'docm dotm xlsm xltm xlsb xlam pptm potm ppam ppsm sldm',
  RiskyFileKind.archive: 'zip zipx 7z rar tar gz tgz bz2 tbz tbz2 xz txz zst lz lzh lha ace arj cab z',
};

final _kindOf = {
  for (final e in _extensions.entries)
    for (final x in e.value.split(' ')) x: e.key,
};

/// Runs when opened by itself on Windows, but is an ordinary part of a site.
const _loneScripts = {'js', 'mjs', 'cjs'};

typedef RiskyFile = ({String name, String extension, RiskyFileKind kind});

/// The files among [paths] to warn about, in order. Windows drops trailing dots and spaces, so they never hide an
/// extension.
List<RiskyFile> riskyFiles(List<String> paths) => [
      for (final path in paths)
        ?_risky(path, alone: paths.length == 1),
    ];

RiskyFile? _risky(String path, {required bool alone}) {
  final name = artifactFileName(path);
  final bare = name.replaceFirst(RegExp(r'[\s.]+$'), '');
  final dot = bare.lastIndexOf('.');
  final extension = dot < 0 ? '' : bare.substring(dot + 1).trim().toLowerCase();
  final kind = _kindOf[extension] ?? (alone && _loneScripts.contains(extension) ? RiskyFileKind.script : null);
  return kind == null ? null : (name: name, extension: extension, kind: kind);
}
