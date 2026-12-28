import 'dart:io';

/// Development-time custom 3D vector icon asset generator for NitroQ Desktop.
///
/// Generates transparent, DPI-independent SVG icons with smooth linear gradients,
/// rounded 3D geometry, upper-left specular highlights, and colored contact shadows
/// inside `assets/icons_3d/`. Run manually during development:
/// `dart run tool/generate_nitro_icons.dart`
void main() {
  final outDir = Directory('assets/icons_3d');
  if (!outDir.existsSync()) {
    outDir.createSync(recursive: true);
  }

  final specs = <String, String>{
    'dashboard.svg': _dashboardSvg(),
    'printers.svg': _printersSvg(),
    'shared_folder.svg': _sharedFolderSvg(withUser: false),
    'shared_folder_user.svg': _sharedFolderSvg(withUser: true),
    'connect_phone.svg': _connectPhoneSvg(),
    'print_queue_sheet.svg': _printQueueSheetSvg(),
    'print_queue_docs.svg': _printQueueDocsSvg(),
    'wifi.svg': _wifiSvg(),
    'settings_slate.svg': _gearSvg('#A6B5D8', '#536B9B', '#3E517A'),
    'settings_purple.svg': _gearSvg('#A467FF', '#6925ED', '#5319C6'),
    'security.svg': _securitySvg(),
    'paired_devices.svg': _pairedDevicesSvg(),
    'print_document.svg': _printDocumentWhiteSvg(),
    'refresh.svg': _refreshSvg(),
    'theme_sun.svg': _sunSvg(),
    'theme_moon.svg': _moonSvg(),
    'restart.svg': _restartSvg(),
    'stop.svg': _stopSvg(),
    'copy.svg': _copySvg(),
    'rotate_pin.svg': _rotateSvg(),
    'history.svg': _historySvg(),
    'recent_printer_3d.svg': _recentPrinter3dSvg(),
  };

  for (final entry in specs.entries) {
    final file = File('${outDir.path}/${entry.key}');
    file.writeAsStringSync(entry.value);
  }
  stdout.writeln('Generated ${specs.length} custom 3D SVG icons in ${outDir.path}/');
}

String _svgWrap(String defs, String body, {int size = 64}) => '''
<svg xmlns="http://www.w3.org/2000/svg" width="$size" height="$size" viewBox="0 0 $size $size" fill="none">
  <defs>
    $defs
  </defs>
  $body
</svg>
''';

String _dashboardSvg() => _svgWrap('''
  <linearGradient id="g" x1="8" y1="8" x2="56" y2="56" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#A467FF"/>
    <stop offset="100%" stop-color="#6925ED"/>
  </linearGradient>
  <filter id="s" x="-20%" y="-20%" width="140%" height="140%">
    <feDropShadow dx="0" dy="3" stdDeviation="2.5" flood-color="#6925ED" flood-opacity="0.32"/>
  </filter>
''', '''
  <g filter="url(#s)">
    <rect x="8" y="8" width="21" height="21" rx="7" fill="url(#g)"/>
    <rect x="35" y="8" width="21" height="21" rx="7" fill="url(#g)"/>
    <rect x="8" y="35" width="21" height="21" rx="7" fill="url(#g)"/>
    <rect x="35" y="35" width="21" height="21" rx="7" fill="url(#g)"/>
  </g>
  <rect x="10" y="10" width="12" height="5" rx="2.5" fill="#FFFFFF" fill-opacity="0.28"/>
  <rect x="37" y="10" width="12" height="5" rx="2.5" fill="#FFFFFF" fill-opacity="0.28"/>
  <rect x="10" y="37" width="12" height="5" rx="2.5" fill="#FFFFFF" fill-opacity="0.28"/>
  <rect x="37" y="37" width="12" height="5" rx="2.5" fill="#FFFFFF" fill-opacity="0.28"/>
''');

String _printersSvg() => _svgWrap('''
  <linearGradient id="b" x1="10" y1="18" x2="54" y2="48" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#42CEFF"/>
    <stop offset="100%" stop-color="#0078FF"/>
  </linearGradient>
  <linearGradient id="p" x1="20" y1="34" x2="44" y2="54" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FFFFFF"/>
    <stop offset="100%" stop-color="#DCE4FA"/>
  </linearGradient>
''', '''
  <rect x="18" y="10" width="28" height="14" rx="5" fill="#2BB8FF"/>
  <rect x="8" y="21" width="48" height="24" rx="10" fill="url(#b)"/>
  <rect x="12" y="23" width="32" height="5" rx="2.5" fill="#FFFFFF" fill-opacity="0.32"/>
  <rect x="19" y="36" width="26" height="18" rx="5" fill="url(#p)"/>
''');

String _sharedFolderSvg({required bool withUser}) => _svgWrap('''
  <linearGradient id="back" x1="8" y1="12" x2="48" y2="36" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FFE068"/>
    <stop offset="100%" stop-color="#FFA212"/>
  </linearGradient>
  <linearGradient id="front" x1="8" y1="22" x2="56" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FFD34D"/>
    <stop offset="100%" stop-color="#FF9200"/>
  </linearGradient>
''', '''
  <path d="M8 18C8 14.1 11.1 11 15 11H24.2C26.4 11 28.4 12.1 29.7 13.9L31.8 17H49C52.9 17 56 20.1 56 24V44C56 47.9 52.9 51 49 51H15C11.1 51 8 47.9 8 44V18Z" fill="url(#back)"/>
  <rect x="8" y="21" width="48" height="31" rx="9" fill="url(#front)"/>
  <rect x="12" y="23.5" width="32" height="4.5" rx="2.2" fill="#FFFFFF" fill-opacity="0.34"/>
  ${withUser ? '<circle cx="32" cy="31.5" r="4.5" fill="#FFFFFF"/><path d="M23 44.5C23 40.3 27 37.5 32 37.5C37 37.5 41 40.3 41 44.5V45.5H23V44.5Z" fill="#FFFFFF"/>' : ''}
''');

String _connectPhoneSvg() => _svgWrap('''
  <linearGradient id="q" x1="8" y1="8" x2="56" y2="56" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#C17AFF"/>
    <stop offset="100%" stop-color="#8134FF"/>
  </linearGradient>
''', '''
  <rect x="9" y="9" width="20" height="20" rx="6" stroke="url(#q)" stroke-width="5.5"/>
  <rect x="35" y="9" width="20" height="20" rx="6" stroke="url(#q)" stroke-width="5.5"/>
  <rect x="9" y="35" width="20" height="20" rx="6" stroke="url(#q)" stroke-width="5.5"/>
  <path d="M38 38L52 52M52 38L38 52" stroke="url(#q)" stroke-width="6" stroke-linecap="round"/>
''');

String _printQueueSheetSvg() => _svgWrap('''
  <linearGradient id="c" x1="12" y1="10" x2="52" y2="54" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FF9292"/>
    <stop offset="100%" stop-color="#FF414B"/>
  </linearGradient>
''', '''
  <rect x="14" y="10" width="38" height="44" rx="10" fill="url(#c)"/>
  <rect x="10" y="42" width="40" height="12" rx="6" fill="#FF4B55"/>
  <rect x="22" y="21" width="22" height="4.5" rx="2.2" fill="#FFFFFF"/>
  <rect x="22" y="30" width="16" height="4.5" rx="2.2" fill="#FFFFFF"/>
''');

String _printQueueDocsSvg() => _svgWrap('''
  <linearGradient id="d1" x1="10" y1="12" x2="46" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#9A5CFF"/>
    <stop offset="100%" stop-color="#6925ED"/>
  </linearGradient>
  <linearGradient id="d2" x1="18" y1="8" x2="54" y2="48" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#B982FF"/>
    <stop offset="100%" stop-color="#783BFF"/>
  </linearGradient>
''', '''
  <rect x="10" y="15" width="34" height="41" rx="8" fill="url(#d1)"/>
  <rect x="18" y="8" width="36" height="42" rx="8" fill="url(#d2)"/>
  <rect x="25" y="18" width="22" height="4.2" rx="2.1" fill="#FFFFFF"/>
  <rect x="25" y="27" width="16" height="4.2" rx="2.1" fill="#FFFFFF"/>
  <rect x="25" y="36" width="20" height="4.2" rx="2.1" fill="#FFFFFF"/>
''');

String _wifiSvg() => _svgWrap('''
  <linearGradient id="w" x1="10" y1="14" x2="54" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#38D5FF"/>
    <stop offset="100%" stop-color="#008DFF"/>
  </linearGradient>
''', '''
  <path d="M11 25C22.6 13.4 41.4 13.4 53 25" stroke="url(#w)" stroke-width="6" stroke-linecap="round"/>
  <path d="M19.5 34.5C26.4 27.6 37.6 27.6 44.5 34.5" stroke="url(#w)" stroke-width="6" stroke-linecap="round"/>
  <circle cx="32" cy="46" r="5.5" fill="url(#w)"/>
''');

String _gearSvg(String c1, String c2, String hole) => _svgWrap('''
  <linearGradient id="g" x1="10" y1="10" x2="54" y2="54" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="$c1"/>
    <stop offset="100%" stop-color="$c2"/>
  </linearGradient>
''', '''
  <g fill="url(#g)">
    <circle cx="32" cy="32" r="19"/>
    <rect x="27" y="7" width="10" height="50" rx="4.5"/>
    <rect x="7" y="27" width="50" height="10" rx="4.5"/>
    <rect x="27" y="7" width="10" height="50" rx="4.5" transform="rotate(45 32 32)"/>
    <rect x="27" y="7" width="10" height="50" rx="4.5" transform="rotate(135 32 32)"/>
  </g>
  <circle cx="32" cy="32" r="7.5" fill="#FFFFFF" stroke="$hole" stroke-width="1.5"/>
''');

String _securitySvg() => _svgWrap('''
  <linearGradient id="s" x1="14" y1="8" x2="50" y2="56" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#49F4D1"/>
    <stop offset="100%" stop-color="#00B99C"/>
  </linearGradient>
''', '''
  <path d="M32 7L51 14.5V29.5C51 42.3 42.8 52.1 32 56.5C21.2 52.1 13 42.3 13 29.5V14.5L32 7Z" fill="url(#s)"/>
  <path d="M23 32L29.5 38.5L42 25" stroke="#FFFFFF" stroke-width="5.2" stroke-linecap="round" stroke-linejoin="round"/>
''');

String _pairedDevicesSvg() => _svgWrap('''
  <linearGradient id="m" x1="8" y1="12" x2="48" y2="46" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#67FFE0"/>
    <stop offset="100%" stop-color="#00C8AD"/>
  </linearGradient>
''', '''
  <rect x="8" y="13" width="38" height="29" rx="7" fill="url(#m)"/>
  <rect x="13" y="18" width="28" height="19" rx="4" fill="#B5FFF1" fill-opacity="0.38"/>
  <rect x="20" y="44" width="14" height="4.5" rx="2.2" fill="url(#m)"/>
  <rect x="35" y="23" width="20" height="31" rx="6.5" fill="url(#m)" stroke="#FFFFFF" stroke-width="2.2"/>
  <circle cx="45" cy="49" r="2.2" fill="#FFFFFF"/>
''');

String _printDocumentWhiteSvg() => _svgWrap('', '''
  <rect x="19" y="12" width="26" height="12" rx="4" fill="#FFFFFF" fill-opacity="0.88"/>
  <rect x="10" y="22" width="44" height="22" rx="8" fill="#FFFFFF"/>
  <rect x="20" y="36" width="24" height="16" rx="4" fill="#EAE6FF"/>
''');

String _refreshSvg() => _svgWrap('''
  <linearGradient id="r" x1="12" y1="12" x2="52" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#42C9FF"/>
    <stop offset="100%" stop-color="#008CFF"/>
  </linearGradient>
''', '''
  <path d="M16 27C18.2 18.6 25.8 13 34.5 13.5C41.8 13.9 48.1 18.5 50.6 25.1" stroke="url(#r)" stroke-width="6" stroke-linecap="round"/>
  <path d="M48 37C45.8 45.4 38.2 51 29.5 50.5C22.2 50.1 15.9 45.5 13.4 38.9" stroke="url(#r)" stroke-width="6" stroke-linecap="round"/>
  <path d="M51 15L52 27L40 25" fill="url(#r)"/>
  <path d="M13 49L12 37L24 39" fill="url(#r)"/>
''');

String _sunSvg() => _svgWrap('''
  <linearGradient id="sun" x1="16" y1="16" x2="48" y2="48" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FFE065"/>
    <stop offset="100%" stop-color="#FF9D00"/>
  </linearGradient>
''', '''
  <circle cx="32" cy="32" r="12" fill="url(#sun)"/>
  <rect x="29.5" y="7" width="5" height="9" rx="2.5" fill="url(#sun)"/>
  <rect x="29.5" y="48" width="5" height="9" rx="2.5" fill="url(#sun)"/>
  <rect x="7" y="29.5" width="9" height="5" rx="2.5" fill="url(#sun)"/>
  <rect x="48" y="29.5" width="9" height="5" rx="2.5" fill="url(#sun)"/>
  <rect x="29.5" y="7" width="5" height="9" rx="2.5" fill="url(#sun)" transform="rotate(45 32 32)"/>
  <rect x="29.5" y="48" width="5" height="9" rx="2.5" fill="url(#sun)" transform="rotate(45 32 32)"/>
  <rect x="29.5" y="7" width="5" height="9" rx="2.5" fill="url(#sun)" transform="rotate(135 32 32)"/>
  <rect x="29.5" y="48" width="5" height="9" rx="2.5" fill="url(#sun)" transform="rotate(135 32 32)"/>
''');

String _moonSvg() => _svgWrap('''
  <linearGradient id="moon" x1="14" y1="12" x2="50" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#9BB1FF"/>
    <stop offset="100%" stop-color="#5D74EB"/>
  </linearGradient>
''', '''
  <path d="M40.5 14C30.3 15.1 22.8 23.7 23.2 34C23.6 44.3 31.8 52.3 42 52.3C46.1 52.3 49.9 50.9 53 48.5C47.8 53.1 40.8 55.6 33.4 54.8C21.1 53.5 11.7 43 12 30.6C12.3 19.3 20.6 10 31.7 8.4C35 7.9 38 8.3 40.5 14Z" fill="url(#moon)"/>
''');

String _restartSvg() => _svgWrap('''
  <linearGradient id="pw" x1="12" y1="10" x2="52" y2="54" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#4DE8C2"/>
    <stop offset="100%" stop-color="#00B89C"/>
  </linearGradient>
''', '''
  <path d="M21 17.5C15.5 21.4 12 27.8 12 35C12 46 21 55 32 55C43 55 52 46 52 35C52 27.8 48.5 21.4 43 17.5" stroke="url(#pw)" stroke-width="6.2" stroke-linecap="round"/>
  <rect x="28.8" y="9" width="6.4" height="22" rx="3.2" fill="url(#pw)"/>
''');

String _stopSvg() => _svgWrap('''
  <linearGradient id="st" x1="12" y1="12" x2="52" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FF8686"/>
    <stop offset="100%" stop-color="#FF4646"/>
  </linearGradient>
''', '''
  <rect x="12" y="12" width="40" height="40" rx="12" fill="url(#st)"/>
  <rect x="24" y="24" width="16" height="16" rx="4" fill="#FFFFFF"/>
''');

String _copySvg() => _svgWrap('''
  <linearGradient id="cp" x1="14" y1="12" x2="52" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#A467FF"/>
    <stop offset="100%" stop-color="#6925ED"/>
  </linearGradient>
''', '''
  <rect x="12" y="18" width="28" height="34" rx="7" stroke="url(#cp)" stroke-width="5"/>
  <rect x="24" y="10" width="28" height="34" rx="7" fill="url(#cp)"/>
''');

String _rotateSvg() => _svgWrap('''
  <linearGradient id="rt" x1="12" y1="12" x2="52" y2="52" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#A467FF"/>
    <stop offset="100%" stop-color="#6925ED"/>
  </linearGradient>
''', '''
  <path d="M46 21C42.2 15.6 35.6 12.6 28.6 13.7C19.2 15.2 12.5 23.8 13.6 33.3C14.7 42.8 23.3 49.5 32.8 48.4C40.1 47.6 46.1 42.2 47.9 35.2" stroke="url(#rt)" stroke-width="6" stroke-linecap="round"/>
  <path d="M49 11L49 24L36 22" fill="url(#rt)"/>
''');

String _historySvg() => _svgWrap('''
  <linearGradient id="hs" x1="10" y1="10" x2="54" y2="54" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#A467FF"/>
    <stop offset="100%" stop-color="#6925ED"/>
  </linearGradient>
''', '''
  <circle cx="32" cy="32" r="20" stroke="url(#hs)" stroke-width="5.5"/>
  <path d="M32 21V33L40 38" stroke="url(#hs)" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>
''');

String _recentPrinter3dSvg() => _svgWrap('''
  <linearGradient id="lp" x1="12" y1="24" x2="84" y2="72" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#9BA8FF"/>
    <stop offset="100%" stop-color="#6E78F7"/>
  </linearGradient>
  <linearGradient id="paper" x1="30" y1="50" x2="66" y2="84" gradientUnits="userSpaceOnUse">
    <stop offset="0%" stop-color="#FFFFFF"/>
    <stop offset="100%" stop-color="#DDE2FB"/>
  </linearGradient>
''', '''
  <rect x="28" y="12" width="40" height="22" rx="7" fill="#E6E9FC"/>
  <rect x="12" y="28" width="72" height="36" rx="14" fill="url(#lp)"/>
  <circle cx="72" cy="40" r="4.5" fill="#00F279"/>
  <rect x="28" y="52" width="40" height="28" rx="7" fill="url(#paper)"/>
  <rect x="36" y="61" width="24" height="4" rx="2" fill="#B6BEEC"/>
  <rect x="36" y="69" width="18" height="4" rx="2" fill="#B6BEEC"/>
''', size: 96);
