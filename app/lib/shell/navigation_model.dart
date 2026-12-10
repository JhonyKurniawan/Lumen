import '../widgets/lumen_icons.dart';

enum NavDestination {
  library('Library', LumenIconName.library),
  browse('Browse', LumenIconName.browse),
  history('History', LumenIconName.history),
  extensions('Ekstensi', LumenIconName.extensions),
  settings('Setting', LumenIconName.settings);

  const NavDestination(this.label, this.icon);

  final String label;
  final LumenIconName icon;
}

enum ContentKind {
  anime('Anime'),
  film('Film'),
  video('Video');

  const ContentKind(this.label);

  final String label;
}
