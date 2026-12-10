import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

enum LumenIconName {
  library,
  browse,
  history,
  extensions,
  settings,
  search,
  download,
  check,
  sort,
  grid,
  list,
  back,
  play,
  pause,
  bookmark,
  bookmarked,
  pc,
  phone,
  cloud,
  plus,
  close,
  skip,
  next,
  speed,
  bell,
  user,
  palette,
  wifi,
  qr,
  trash,
  info,
  clock,
  repo,
  chevron,
  refresh,
  forward,
  sub,
  quality,
  repeat,
  pip,
  volume,
  volumeLow,
  volumeMute,
  fullscreen,
  fullscreenExit,
  edit,
  arrowUp,
  arrowDown,
  checklist,
  dragHandle,
}

class LumenIcon extends StatelessWidget {
  const LumenIcon(
    this.name, {
    super.key,
    this.size = 22,
    this.color,
  });

  final LumenIconName name;
  final double size;
  final Color? color;

  static const Map<LumenIconName, String> _paths = {
    LumenIconName.library:
        '<path d="M4 5h4v14H4zM10 5h4v14h-4z"/><path d="m16.5 5.6 3.6-1 3.4 13.5-3.6 1z" transform="translate(-2 0)"/>',
    LumenIconName.browse:
        '<circle cx="12" cy="12" r="9"/><path d="m15.5 8.5-2 5-5 2 2-5z"/>',
    LumenIconName.history:
        '<path d="M3 12a9 9 0 1 0 3-6.7"/><path d="M3 4v4h4"/><path d="M12 7v5l3 2"/>',
    LumenIconName.extensions:
        '<path d="M9 4h4a2 2 0 0 1 2 2v1h1a2 2 0 1 1 0 4h-1v3a2 2 0 0 1-2 2h-3v-1a2 2 0 1 0-4 0v1H4V12h1a2 2 0 1 0 0-4H4V6a2 2 0 0 1 2-2z" transform="translate(2 2)"/>',
    LumenIconName.settings:
        '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>',
    LumenIconName.search:
        '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
    LumenIconName.download:
        '<path d="M12 4v11"/><path d="m7 10 5 5 5-5"/><path d="M5 20h14"/>',
    LumenIconName.check: '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
    LumenIconName.sort: '<path d="M4 6h16M7 12h10M10 18h4"/>',
    LumenIconName.grid:
        '<rect x="4" y="4" width="7" height="7" rx="2"/><rect x="13" y="4" width="7" height="7" rx="2"/><rect x="4" y="13" width="7" height="7" rx="2"/><rect x="13" y="13" width="7" height="7" rx="2"/>',
    LumenIconName.list:
        '<path d="M9 6h11M9 12h11M9 18h11"/><circle cx="4.5" cy="6" r="1"/><circle cx="4.5" cy="12" r="1"/><circle cx="4.5" cy="18" r="1"/>',
    LumenIconName.back: '<path d="m15 5-7 7 7 7"/>',
    LumenIconName.play:
        '<path d="M8 5.5v13a1 1 0 0 0 1.5.9l10.4-6.5a1 1 0 0 0 0-1.8L9.5 4.6A1 1 0 0 0 8 5.5z"/>',
    LumenIconName.pause: '<path d="M8 5v14M16 5v14"/>',
    LumenIconName.bookmark:
        '<path d="M7 4h10a1 1 0 0 1 1 1v15l-6-4-6 4V5a1 1 0 0 1 1-1z"/>',
    LumenIconName.bookmarked:
        '<path d="M7 4h10a1 1 0 0 1 1 1v15l-6-4-6 4V5a1 1 0 0 1 1-1z" fill="currentColor"/>',
    LumenIconName.pc:
        '<rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/>',
    LumenIconName.phone:
        '<rect x="7" y="3" width="10" height="18" rx="2.5"/><path d="M11 18h2"/>',
    LumenIconName.cloud:
        '<path d="M7 18a4.5 4.5 0 0 1-.5-9A6 6 0 0 1 18 8.5a4.5 4.5 0 0 1-.5 9.5z"/>',
    LumenIconName.plus: '<path d="M12 5v14M5 12h14"/>',
    LumenIconName.close: '<path d="M6 6l12 12M18 6 6 18"/>',
    LumenIconName.skip: '<path d="M5 5v14l9-7z"/><path d="M17 5v14"/>',
    LumenIconName.next: '<path d="M5 5v14l10-7z"/><path d="M19 5v14"/>',
    LumenIconName.speed:
        '<path d="M12 13 16 8"/><path d="M4.5 18a9 9 0 1 1 15 0"/>',
    LumenIconName.bell:
        '<path d="M6 16V11a6 6 0 1 1 12 0v5l1.5 2h-15z"/><path d="M10 20a2 2 0 0 0 4 0"/>',
    LumenIconName.user:
        '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
    LumenIconName.palette:
        '<path d="M12 3a9 9 0 1 0 0 18c1.2 0 2-.8 2-1.8 0-1.4-1.6-1.6-1.6-3 0-1 .8-1.7 1.8-1.7H17a4 4 0 0 0 4-4C21 6.4 17 3 12 3z"/><circle cx="7.5" cy="11" r="1"/><circle cx="10" cy="7" r="1"/><circle cx="15" cy="7" r="1"/>',
    LumenIconName.wifi:
        '<path d="M2 9a15 15 0 0 1 20 0"/><path d="M5.5 12.5a10 10 0 0 1 13 0"/><path d="M9 16a5 5 0 0 1 6 0"/><circle cx="12" cy="19.5" r="1"/>',
    LumenIconName.qr:
        '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3M21 14v7h-4M14 18v3"/>',
    LumenIconName.trash:
        '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>',
    LumenIconName.info:
        '<circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.5"/>',
    LumenIconName.clock:
        '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    LumenIconName.repo:
        '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/>',
    LumenIconName.chevron: '<path d="m9 6 6 6-6 6"/>',
    LumenIconName.refresh:
        '<path d="M20 11a8 8 0 1 0 2 5.3"/><path d="M20 4v7h-7"/>',
    LumenIconName.forward:
        '<path d="M4 12a8 8 0 1 1 2.3 5.6"/><path d="M4 18v-4h4"/>',
    LumenIconName.sub:
        '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M7 13h4M13 13h4M7 16h7"/>',
    LumenIconName.quality:
        '<path d="M4 7h10M4 17h6M18 7h2M14 17h6"/><circle cx="16" cy="7" r="2"/><circle cx="12" cy="17" r="2"/>',
    LumenIconName.repeat:
        '<path d="m17 2 4 4-4 4"/><path d="M3 11V9a4 4 0 0 1 4-4h14"/><path d="m7 22-4-4 4-4"/><path d="M21 13v2a4 4 0 0 1-4 4H3"/>',
    LumenIconName.pip:
        '<rect x="3" y="5" width="18" height="14" rx="2"/><rect x="12" y="11" width="7" height="6" rx="1"/>',
    LumenIconName.volume:
        '<path d="M11 5 6 9H3v6h3l5 4V5z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/><path d="M18.5 5.5a9 9 0 0 1 0 13"/>',
    LumenIconName.volumeLow:
        '<path d="M11 5 6 9H3v6h3l5 4V5z"/><path d="M15.5 8.5a5 5 0 0 1 0 7"/>',
    LumenIconName.volumeMute:
        '<path d="M11 5 6 9H3v6h3l5 4V5z"/><path d="m16 9 5 6M21 9l-5 6"/>',
    LumenIconName.fullscreen:
        '<path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/>',
    LumenIconName.fullscreenExit:
        '<path d="M9 4v5H4M15 4v5h5M9 20v-5H4M15 20v-5h5"/>',
    LumenIconName.edit:
        '<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/>',
    LumenIconName.arrowUp: '<path d="m18 15-6-6-6 6"/>',
    LumenIconName.arrowDown: '<path d="m6 9 6 6 6-6"/>',
    LumenIconName.checklist:
        '<rect x="3" y="4" width="6" height="6" rx="1.5"/><path d="m4.5 7 1.2 1.2 2-2.2"/><path d="M13 7h8"/><rect x="3" y="14" width="6" height="6" rx="1.5"/><path d="m4.5 17 1.2 1.2 2-2.2"/><path d="M13 17h8"/>',
    LumenIconName.dragHandle:
        '<circle cx="9" cy="6" r="1" fill="currentColor"/><circle cx="15" cy="6" r="1" fill="currentColor"/><circle cx="9" cy="12" r="1" fill="currentColor"/><circle cx="15" cy="12" r="1" fill="currentColor"/><circle cx="9" cy="18" r="1" fill="currentColor"/><circle cx="15" cy="18" r="1" fill="currentColor"/>',
  };

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? IconTheme.of(context).color ?? Colors.black;
    final body = _paths[name] ?? '';
    final svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">$body</svg>';
    return SvgPicture.string(
      svg,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(resolvedColor, BlendMode.srcIn),
    );
  }
}

class LumenLogo extends StatelessWidget {
  const LumenLogo({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/icons/app_icon.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'Logo Lumen',
    );
  }
}
