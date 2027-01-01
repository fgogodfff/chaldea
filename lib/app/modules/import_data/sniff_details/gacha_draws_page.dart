import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saver_gallery/saver_gallery.dart';

import 'package:webview_flutter/webview_flutter.dart';

import 'package:chaldea/app/modules/common/web_page.dart';
import 'package:chaldea/app/tools/icon_cache_manager.dart';
import 'package:chaldea/generated/l10n.dart';
import 'package:chaldea/models/gamedata/mst_data.dart';
import 'package:chaldea/models/models.dart';
import 'package:chaldea/packages/language.dart';
import 'package:chaldea/packages/logger.dart';
import 'package:chaldea/packages/platform/platform.dart';
import 'package:chaldea/utils/utils.dart';
import 'package:chaldea/widgets/widgets.dart';

import 'gacha_draws_data.dart';

/// "抽卡统计与卡池记录" workbench, reusing the exporter's `draws-stats.js`.
class GachaDrawsPage extends StatefulWidget {
  final Region region;
  final List<UserGachaEntity> records;
  final Map<int, MstGacha> gachas;
  final List<UserServantEntity> userSvt;
  final List<UserServantEntity> userSvtStorage;
  final List<UserServantCollectionEntity> userSvtCollection;
  final String? masterName;

  const GachaDrawsPage({
    super.key,
    required this.region,
    required this.records,
    required this.gachas,
    required this.userSvt,
    required this.userSvtStorage,
    required this.userSvtCollection,
    this.masterName,
  });

  @override
  State<GachaDrawsPage> createState() => _GachaDrawsPageState();
}

class _GachaDrawsPageState extends State<GachaDrawsPage> {
  static const _chunkLength = 180000;
  static const _bridgeScript = r'''
(function(){
  var origFetch = window.fetch ? window.fetch.bind(window) : null;
  var pending = {};
  var seq = 0;
  window.__chaldeaStatsBridge = {
    chunk: function(id, b64){ var p = pending[id]; if (p) p.chunks.push(b64); },
    finish: function(id){ var p = pending[id]; if (!p) return; delete pending[id]; p.resolve(p.chunks.join("")); },
    miss: function(id){ var p = pending[id]; if (!p) return; delete pending[id]; p.resolve(null); }
  };
  function request(url) {
    return new Promise(function(resolve){
      var id = ++seq;
      pending[id] = {chunks: [], resolve: resolve};
      window.ChaldeaStats.postMessage(JSON.stringify({id: id, url: String(url)}));
    });
  }
  window.fetch = function(input, init) {
    var url = typeof input === "string" ? input : ((input && input.url) || "");
    if (!url || url.indexOf("data:") === 0 || url.indexOf("blob:") === 0) {
      return origFetch ? origFetch(input, init) : Promise.reject(new Error("fetch unavailable"));
    }
    if (url.indexOf("/api/gachas/draws") >= 0) {
      return Promise.resolve(new Response(JSON.stringify(window.__STATS_DRAWS__ || {}), {status: 200, headers: {"Content-Type": "application/json"}}));
    }
    return request(url).then(function(b64){
      if (b64 == null) return new Response("", {status: 404});
      var bin = atob(b64), arr = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
      var type = "application/octet-stream";
      if (url.indexOf(".png") >= 0) type = "image/png";
      else if (url.indexOf(".webp") >= 0) type = "image/webp";
      else if (url.indexOf(".json") >= 0) type = "application/json";
      return new Response(arr, {status: 200, headers: {"Content-Type": type}});
    });
  };
  window.fgoDesktopSavePoster = function(dataUrl, fname) {
    try {
      var s = String(dataUrl || "");
      var i = s.indexOf(",");
      var b64 = i >= 0 ? s.slice(i + 1) : s;
      var id = "poster-" + Date.now() + "-" + (++seq);
      var size = 120000;
      var name = String(fname || "fgo-draws-ranking.png");
      if (!b64.length) {
        window.ChaldeaStats.postMessage(JSON.stringify({type: "savePosterChunk", id: id, name: name, chunk: "", last: true}));
      } else {
        for (var p = 0; p < b64.length; p += size) {
          window.ChaldeaStats.postMessage(JSON.stringify({
            type: "savePosterChunk", id: id, name: name,
            chunk: b64.slice(p, p + size), last: p + size >= b64.length
          }));
        }
      }
      return Promise.resolve(true);
    } catch (e) { return Promise.reject(e); }
  };
})();
''';

  String? _html;
  WebViewController? _controller;
  Object? _error;
  final BytesBuilder _posterBytes = BytesBuilder(copy: false);
  String? _posterId;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      final payload = GachaDrawsData.buildPayload(
        region: widget.region,
        records: widget.records,
        gachas: widget.gachas,
        userSvt: widget.userSvt,
        userSvtStorage: widget.userSvtStorage,
        userSvtCollection: widget.userSvtCollection,
        masterName: widget.masterName,
      );
      final css = await rootBundle.loadString('res/stats/draws-stats.css');
      var js = await rootBundle.loadString('res/stats/draws-stats.js');
      final quartz = (await rootBundle.load('res/stats/saint-quartz.webp')).buffer.asUint8List();
      const quartzDecl = r'const QUARTZ_URL = `${CAREER_CDN}/saint-quartz.webp`;';
      if (js.contains(quartzDecl)) {
        js = js.replaceFirst(quartzDecl, 'const QUARTZ_URL = "data:image/webp;base64,${base64Encode(quartz)}";');
      }
      final payloadJson = jsonEncode(payload).replaceAll('<', r'\u003c');
      final html =
          '''
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light">
<style>
html,body{margin:0;padding:0;background:#eef5fa;}
$css
</style>
</head>
<body>
<div id="draws-browser"></div>
<script>window.__STATS_DRAWS__ = $payloadJson;</script>
<script>$_bridgeScript</script>
<script>$js</script>
<script>
setTimeout(function(){
  window.dispatchEvent(new CustomEvent("fgo-state", {detail:{ready:true, generation:1}}));
}, 0);
</script>
</body>
</html>
''';
      if (!mounted) return;
      setState(() => _html = html);
    } catch (e, s) {
      logger.e('prepare gacha draws page failed', e, s);
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _configure(WebViewController controller) async {
    _controller = controller;
    await controller.addJavaScriptChannel(
      'ChaldeaStats',
      onMessageReceived: (message) => unawaited(_onBridgeMessage(message.message)),
    );
  }

  Future<void> _onBridgeMessage(String message) async {
    final Object? event;
    try {
      event = jsonDecode(message);
    } on FormatException {
      return;
    }
    if (event case {'id': final int id, 'url': final String url}) {
      await _resolve(id, url);
      return;
    }
    if (event case {
      'type': 'savePosterChunk',
      'id': final String id,
      'name': final String name,
      'chunk': final String chunk,
      'last': final bool last,
    }) {
      await _onPosterChunk(id: id, name: name, chunk: chunk, last: last);
    }
  }

  Future<void> _onPosterChunk({
    required String id,
    required String name,
    required String chunk,
    required bool last,
  }) async {
    if (_posterId != id) {
      _posterId = id;
      _posterBytes.clear();
    }
    try {
      if (chunk.isNotEmpty) _posterBytes.add(base64Decode(chunk));
    } catch (e, s) {
      logger.e('decode draws poster chunk failed', e, s);
      _posterId = null;
      _posterBytes.clear();
      return;
    }
    if (!last) return;
    final bytes = _posterBytes.takeBytes();
    _posterId = null;
    if (bytes.isEmpty) return;
    await _savePoster(bytes, name);
  }

  Future<void> _savePoster(Uint8List bytes, String name) async {
    try {
      final dot = name.lastIndexOf('.');
      final now = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final ext = dot > 0 ? name.substring(dot) : '.png';
      final stem = dot > 0 ? name.substring(0, dot) : name;
      final fileName = '$stem-$stamp$ext';
      if (PlatformU.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        if (info.version.sdkInt < 29) {
          final status = await Permission.storage.request();
          if (!status.isGranted) {
            EasyLoading.showError(S.current.failed);
            return;
          }
        }
      }
      final result = await SaverGallery.saveImage(bytes, quality: 100, fileName: fileName, skipIfExists: false);
      if (result.isSuccess) {
        EasyLoading.showSuccess(Language.isZH ? '已保存到相册' : 'Saved to gallery');
      } else {
        EasyLoading.showError(result.errorMessage ?? S.current.failed);
      }
    } catch (e, s) {
      logger.e('save draws poster failed', e, s);
      EasyLoading.showError(S.current.failed);
    }
  }

  Future<void> _resolve(int id, String url) async {
    try {
      final face = RegExp(r'/api/gachas/face/(\d+)\.png').firstMatch(url);
      if (face != null) {
        final sid = int.tryParse(face.group(1)!);
        final data = sid == null ? null : await _fetchImage(AssetURL(Region.jp).face(sid, 0));
        if (data != null) {
          await _send(id, data);
        } else {
          await _miss(id);
        }
        return;
      }
      final banner = RegExp(r'/api/gachas/(\d+)/image').firstMatch(url);
      if (banner != null) {
        final gachaId = int.tryParse(banner.group(1)!);
        final imageId = gachaId == null ? 0 : (widget.gachas[gachaId]?.imageId ?? 0);
        if (imageId > 0) {
          final data = await _fetchImage(AssetURL(widget.region).summonBanner(imageId));
          if (data != null) {
            await _send(id, data);
            return;
          }
        }
        await _miss(id);
        return;
      }
      if (url.contains('saint-quartz.webp')) {
        final data = (await rootBundle.load('res/stats/saint-quartz.webp')).buffer.asUint8List();
        await _send(id, data);
        return;
      }
      await _miss(id);
    } catch (e, s) {
      logger.e('gacha draws asset failed', e, s);
      await _miss(id);
    }
  }

  Future<Uint8List?> _fetchImage(String url) async {
    final path = await AtlasIconLoader.i.download(url, singleAttemptTimeout: const Duration(seconds: 8));
    final filePath = path ?? AtlasIconLoader.i.atlasUrlToFp(url);
    if (filePath == null) return null;
    final file = File(filePath);
    if (!await file.exists() || await file.length() == 0) return null;
    return file.readAsBytes();
  }

  Future<void> _send(int id, Uint8List bytes) async {
    final b64 = base64Encode(bytes);
    for (int offset = 0; offset < b64.length; offset += _chunkLength) {
      final end = math.min(offset + _chunkLength, b64.length);
      await _call(
        'window.__chaldeaStatsBridge&&window.__chaldeaStatsBridge.chunk($id, ${jsonEncode(b64.substring(offset, end))})',
      );
    }
    await _call('window.__chaldeaStatsBridge&&window.__chaldeaStatsBridge.finish($id)');
  }

  Future<void> _miss(int id) async {
    await _call('window.__chaldeaStatsBridge&&window.__chaldeaStatsBridge.miss($id)');
  }

  Future<void> _call(String script) async {
    try {
      await _controller?.runJavaScript(script);
    } catch (e, s) {
      logger.e('gacha draws bridge call failed', e, s);
    }
  }

  @override
  Widget build(BuildContext context) {
    final html = _html;
    if (html == null) {
      return Scaffold(
        appBar: AppBar(title: Text(Language.isZH ? '抽卡统计与卡池记录' : 'Summon Stats & Records')),
        body: Center(child: _error == null ? const CircularProgressIndicator() : Text('${S.current.error}\n$_error')),
      );
    }
    return WebViewPage.html(
      html: html,
      title: Language.isZH ? '抽卡统计与卡池记录' : 'Summon Stats & Records',
      darkMode: false,
      configureHtmlController: _configure,
    );
  }
}
