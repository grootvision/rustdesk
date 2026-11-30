import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/netland_theme.dart';
import 'package:url_launcher/url_launcher.dart';

/// Address of ads.json. The build script replaces the placeholder with the
/// value given to the GitHub workflow (input "ads_url").
const String kNetlandAdsUrl = '__NETLAND_ADS_URL__';

const String _kCacheKey = 'netland-ads-cache';
const Duration _kRefresh = Duration(minutes: 10);

class NlAdItem {
  NlAdItem({
    required this.id,
    required this.type,
    this.title = '',
    this.body = '',
    this.image = '',
    this.video = '',
    this.link = '',
    this.color,
  });

  final String id;
  final String type; // text | image | video
  final String title;
  final String body;
  final String image;
  final String video;
  final String link;
  final Color? color;

  static String _s(dynamic v) => v is String ? v.trim() : '';

  static Color? _color(String hex) {
    final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(hex);
    if (m == null) return null;
    return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
  }

  static bool _okUrl(String u) {
    final p = Uri.tryParse(u);
    return p != null && (p.scheme == 'https' || p.scheme == 'http');
  }

  /// Returns null when the item is invalid or outside its start/end dates.
  static NlAdItem? fromJson(dynamic j, int index) {
    if (j is! Map) return null;
    final now = DateTime.now();
    final start = DateTime.tryParse(_s(j['start']));
    final end = DateTime.tryParse(_s(j['end']));
    if (start != null && now.isBefore(start)) return null;
    if (end != null && now.isAfter(end.add(const Duration(days: 1)))) {
      return null;
    }
    var type = _s(j['type']).toLowerCase();
    if (type != 'image' && type != 'video') type = 'text';
    final image = _s(j['image']);
    final video = _s(j['video']);
    final link = _s(j['link']);
    final item = NlAdItem(
      id: _s(j['id']).isEmpty ? 'i$index' : _s(j['id']),
      type: type,
      title: _s(j['title']),
      body: _s(j['body']),
      image: _okUrl(image) ? image : '',
      video: _okUrl(video) ? video : '',
      link: _okUrl(link) ? link : '',
      color: _color(_s(j['color'])),
    );
    if (type == 'image' && item.image.isEmpty) return null;
    if (type == 'video' && item.video.isEmpty) return null;
    if (type == 'text' && item.title.isEmpty && item.body.isEmpty) return null;
    return item;
  }
}

class NlAdFeed {
  NlAdFeed({this.items = const [], this.interval = 8, this.enabled = true});
  final List<NlAdItem> items;
  final int interval;
  final bool enabled;

  static NlAdFeed? parse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map) return null;
      final list = j['items'];
      final items = <NlAdItem>[];
      if (list is List) {
        for (var i = 0; i < list.length && items.length < 10; i++) {
          final it = NlAdItem.fromJson(list[i], i);
          if (it != null) items.add(it);
        }
      }
      var iv = j['interval_seconds'];
      final int interval = (iv is num ? iv.toInt() : 8).clamp(4, 60).toInt();
      return NlAdFeed(
          items: items, interval: interval, enabled: j['enabled'] != false);
    } catch (_) {
      return null;
    }
  }
}

Future<String?> _download(String url) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);
  try {
    final u = Uri.parse(url);
    final bust = u.replace(queryParameters: {
      ...u.queryParameters,
      '_': DateTime.now().millisecondsSinceEpoch.toString(),
    });
    final req = await client.getUrl(bust);
    req.headers.set('User-Agent', 'Netland');
    req.headers.set('Cache-Control', 'no-cache');
    final res = await req.close().timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return null;
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 12));
    return body.length > 200000 ? null : body;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<String> _readCache() async {
  try {
    final dynamic v = bind.mainGetLocalOption(key: _kCacheKey);
    final s = await Future.value(v);
    return s is String ? s : '';
  } catch (_) {
    return '';
  }
}

void _writeCache(String text) {
  try {
    bind.mainSetLocalOption(key: _kCacheKey, value: text);
  } catch (_) {}
}

Future<void> _open(String url) async {
  if (url.isEmpty) return;
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Rotating banner (text / image / video) whose content comes from ads.json.
/// Cached on disk, so it still shows the last content when offline.
class NetlandAdBanner extends StatefulWidget {
  const NetlandAdBanner({Key? key}) : super(key: key);

  @override
  State<NetlandAdBanner> createState() => _NetlandAdBannerState();
}

class _NetlandAdBannerState extends State<NetlandAdBanner> {
  NlAdFeed? _feed;
  int _index = 0;
  Timer? _rotate;
  Timer? _refresh;
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _boot();
    _refresh = Timer.periodic(_kRefresh, (_) => _fetch());
  }

  @override
  void dispose() {
    _rotate?.cancel();
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _boot() async {
    final cached = await _readCache();
    if (cached.isNotEmpty) _apply(NlAdFeed.parse(cached));
    await _fetch();
  }

  Future<void> _fetch() async {
    if (kNetlandAdsUrl.isEmpty || kNetlandAdsUrl.startsWith('__')) {
      if (_feed == null) _apply(_welcome());
      return;
    }
    final text = await _download(kNetlandAdsUrl);
    if (text != null) {
      final feed = NlAdFeed.parse(text);
      if (feed != null) {
        _writeCache(text);
        _apply(feed);
        return;
      }
    }
    if (_feed == null) _apply(_welcome());
  }

  NlAdFeed _welcome() => NlAdFeed(items: [
        NlAdItem(
            id: 'welcome',
            type: 'text',
            title: 'به نت لند خوش آمدید',
            body: 'مشاوره، طراحی، اجرا'),
      ]);

  void _apply(NlAdFeed? feed) {
    if (feed == null || !mounted) return;
    setState(() {
      _feed = feed;
      if (_index >= feed.items.length) _index = 0;
    });
    _rotate?.cancel();
    if (feed.items.length > 1) {
      _rotate = Timer.periodic(Duration(seconds: feed.interval), (_) {
        if (!mounted || _hover) return;
        setState(() => _index = (_index + 1) % _feed!.items.length);
      });
    }
  }

  Widget _fallbackBg(NlAdItem it) => Container(
        decoration: BoxDecoration(
          gradient: it.color != null
              ? LinearGradient(colors: [it.color!, it.color!.withOpacity(.75)])
              : NL.brandDiagonal,
        ),
      );

  Widget _net(NlAdItem it, String url) => Image.network(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => _fallbackBg(it),
      );

  Widget _slide(NlAdItem it) {
    Widget bg;
    if (it.type == 'image') {
      bg = _net(it, it.image);
    } else if (it.type == 'video' && it.image.isNotEmpty) {
      bg = _net(it, it.image);
    } else {
      bg = _fallbackBg(it);
    }
    final showText = it.type != 'image' && (it.title.isNotEmpty || it.body.isNotEmpty);
    return Stack(
      key: ValueKey(it.id),
      fit: StackFit.expand,
      children: [
        bg,
        if (it.type == 'video' && it.image.isNotEmpty)
          Container(color: Colors.black.withOpacity(.35)),
        if (showText)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (it.title.isNotEmpty)
                        Text(it.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800)),
                      if (it.body.isNotEmpty) const SizedBox(height: 4),
                      if (it.body.isNotEmpty)
                        Text(it.body,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: Colors.white.withOpacity(.92),
                                fontSize: 12.5,
                                height: 1.5)),
                    ],
                  ),
                ),
                if (it.type == 'video') const SizedBox(width: 12),
                if (it.type == 'video')
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.9),
                        shape: BoxShape.circle),
                    child: const Icon(Icons.play_arrow_rounded,
                        color: NL.violet, size: 30),
                  ),
              ],
            ),
          ),
        if (it.type == 'video' && !showText)
          Center(
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(.9), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded,
                  color: NL.violet, size: 34),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    if (feed == null || !feed.enabled || feed.items.isEmpty) {
      return const SizedBox.shrink();
    }
    final it = feed.items[_index.clamp(0, feed.items.length - 1).toInt()];
    final target = it.type == 'video' ? it.video : it.link;
    return MouseRegion(
      onEnter: (_) => _hover = true,
      onExit: (_) => _hover = false,
      cursor: target.isEmpty ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: target.isEmpty ? null : () => _open(target),
        child: Container(
          height: 104,
          margin: const EdgeInsets.only(top: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: NL.border(context)),
            boxShadow: [
              BoxShadow(
                  color: NL.glow(context),
                  blurRadius: 20,
                  spreadRadius: -6,
                  offset: const Offset(0, 8))
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 450),
                  child: _slide(it),
                ),
                if (feed.items.length > 1)
                  Positioned(
                    bottom: 7,
                    left: 0,
                    right: 0,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < feed.items.length; i++)
                          Container(
                            width: i == _index ? 14 : 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: Colors.white
                                  .withOpacity(i == _index ? .95 : .5),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
