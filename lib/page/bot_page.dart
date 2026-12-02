import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:http/http.dart' as http;
import '../core/services/secure_channel.dart';
import 'package:smartcook/config/api_config.dart';
import 'package:smartcook/core/services/app_session.dart';
import 'package:smartcook/core/theme/app_theme_colors.dart';
import 'package:smartcook/core/theme/shadows.dart';
import 'package:smartcook/page/masakan.dart';
import 'package:smartcook/service/api_service.dart';
import 'package:smartcook/service/offline_manager.dart';
import 'package:smartcook/service/token_service.dart';
import 'reusable/net_image.dart';
import '../core/l10n/strings.dart';

const _brand = Color(0xFF4CAF50);

class BotPage extends StatefulWidget {
  const BotPage({super.key});

  @override
  State<BotPage> createState() => _BotPageState();
}

class _BotPageState extends State<BotPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocus = FocusNode();
  List<Map<String, dynamic>> _messages = [];
  bool _loading = true;

  /// True from the moment a message is sent until its reply is fully shown.
  bool _busy = false;

  /// Messages at or after this index were added in this session and animate in.
  int _animateFrom = 1 << 30;

  // Reveal of the streamed reply. The server sends text in bursts; the
  // ticker shows it at a steady pace that speeds up when far behind, so the
  // reply reads like typing instead of jumping 50 characters at a time.
  String _target = '';
  double _shown = 0;
  bool _streamDone = false;
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  Map<int, List<Map<String, dynamic>>> _recipeEmbeds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_onTick);
    _controller.addListener(() => setState(() {}));
    _loadHistory();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Never swap the list out from under a reply that is still arriving.
    if (state == AppLifecycleState.resumed && !_busy) {
      _loadHistory(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _controller.dispose();
    _scrollController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  Future<void> _loadHistory({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    final res = await ApiService.get('/api/chat/history');
    if (!mounted || _busy) return;
    if (!res.success) {
      if (!silent) setState(() => _loading = false);
      return;
    }
    final list = <Map<String, dynamic>>[];
    final embeds = <int, List<Map<String, dynamic>>>{};
    final data = res.data;
    final raw = data is Map && data['messages'] is List
        ? data['messages'] as List
        : data is List
            ? data
            : const [];
    for (final e in raw) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      list.add(m);
      final cards = m['recipe_embeds'];
      if (m['role'] == 'model' && cards is List) {
        final recipes = [
          for (final r in cards)
            if (r is Map && r.isNotEmpty) Map<String, dynamic>.from(r)
        ];
        if (recipes.isNotEmpty) embeds[list.length - 1] = recipes;
      }
    }
    setState(() {
      _messages = list;
      _recipeEmbeds = embeds;
      _loading = false;
    });
    if (!silent) _jumpToBottom();
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final backlog = _target.length - _shown;
    if (backlog <= 0) {
      if (_streamDone) _finishReveal();
      return;
    }
    // ~45 chars/s at rest, up to several hundred when the backlog is large.
    final speed = 45 + backlog * 3.5;
    _shown = math.min(_target.length.toDouble(), _shown + speed * dt);
    setState(() {
      _messages.last['content'] = _target.substring(0, _shown.floor());
    });
    _followBottom();
  }

  void _startReveal() {
    if (_ticker.isActive) return;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  void _finishReveal() {
    _ticker.stop();
    if (!mounted) return;
    setState(() {
      if (_messages.isNotEmpty && _messages.last['role'] == 'model') {
        _messages.last['content'] = _target;
      }
      _busy = false;
    });
  }

  bool get _nearBottom {
    if (!_scrollController.hasClients) return true;
    final p = _scrollController.position;
    return p.pixels >= p.maxScrollExtent - 120;
  }

  void _followBottom() {
    if (!_nearBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  void _jumpToBottom({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final end = _scrollController.position.maxScrollExtent;
      if (animate) {
        _scrollController.animateTo(end,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic);
      } else {
        _scrollController.jumpTo(end);
      }
    });
  }

  Future<void> _sendMessage([String? preset]) async {
    final text = (preset ?? _controller.text).trim();
    if (text.isEmpty || _busy) return;
    _controller.clear();
    HapticFeedback.lightImpact();

    _ticker.stop();
    _target = '';
    _shown = 0;
    _streamDone = false;

    setState(() {
      _animateFrom = math.min(_animateFrom, _messages.length);
      _messages.add({'role': 'user', 'content': text});
      _messages.add({'role': 'model', 'content': ''});
      _busy = true;
    });
    final modelIndex = _messages.length - 1;
    _jumpToBottom(animate: true);

    final session = AppSession.instance;
    final tokenFuture = TokenService.getToken();
    if (!session.hasSession || session.needsRefresh) {
      try {
        await session.ensureSession();
      } catch (e) {
        debugPrint('[bot] session unavailable: $e');
      }
    }
    final token = await tokenFuture;
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
    };
    final access = session.accessToken;
    if (access != null && access.isNotEmpty) {
      headers['Authorization'] = 'Bearer $access';
    }
    if (token != null && token.isNotEmpty) headers['X-User-Token'] = token;
    final request = http.Request(
        'POST', Uri.parse('${ApiConfig.baseUrl}/api/chat/message-stream'))
      ..headers.addAll(headers)
      ..body = jsonEncode({'message': text});

    try {
      final response = await SecureHttpClient.shared
          .send(request)
          .timeout(const Duration(seconds: 60));
      if (!mounted) return;

      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        String? msg;
        try {
          final j = jsonDecode(body);
          if (j is Map && j['message'] != null) msg = j['message'].toString();
        } catch (_) {}
        _failSend(text, modelIndex, msg);
        return;
      }

      var buffer = '';
      await for (final chunk in response.stream
          .transform(utf8.decoder)
          .timeout(const Duration(seconds: 60))) {
        if (!mounted) return;
        buffer += chunk;
        final parts = buffer.split('\n\n');
        buffer = parts.removeLast();
        for (final part in parts) {
          final line = part
              .split('\n')
              .firstWhere((l) => l.startsWith('data: '), orElse: () => '');
          if (line.isEmpty) continue;
          final payload = line.substring(6).trim();
          if (payload.isEmpty || payload == '[DONE]') continue;
          Map<String, dynamic>? data;
          try {
            final d = jsonDecode(payload);
            if (d is Map<String, dynamic>) data = d;
          } catch (_) {
            continue;
          }
          if (data == null || data['status'] == 'connected') continue;
          if (data['error'] != null) {
            _failSend(text, modelIndex, data['error'].toString());
            return;
          }
          if (data['type'] == 'recipe_embed' && data['recipes'] is List) {
            final recipes = [
              for (final r in data['recipes'] as List)
                if (r is Map) Map<String, dynamic>.from(r)
            ];
            if (recipes.isNotEmpty) {
              setState(() => _recipeEmbeds[modelIndex] = recipes);
              _followBottom();
            }
            continue;
          }
          if (data['done'] == true) {
            final full = data['fullReply']?.toString();
            if (full != null && full.length >= _target.length) _target = full;
            _streamDone = true;
            _startReveal();
            continue;
          }
          final delta = data['text']?.toString();
          if (delta != null && delta.isNotEmpty) {
            _target += delta;
            _startReveal();
          }
        }
      }
      if (!mounted) return;
      _streamDone = true;
      if (_target.isEmpty) {
        _failSend(text, modelIndex, null);
      } else {
        _startReveal();
      }
    } catch (e) {
      debugPrint('[bot] send failed: $e');
      if (mounted) _failSend(text, modelIndex, null, lost: true);
    }
  }

  /// Takes the unanswered pair off the list and puts the text back in the
  /// input, so nothing the user typed is lost.
  void _failSend(String text, int modelIndex, String? message,
      {bool lost = false}) {
    _ticker.stop();
    final s = currentStrings;
    setState(() {
      if (_messages.length > modelIndex) {
        _messages.removeRange(modelIndex - 1, _messages.length);
      }
      _recipeEmbeds.remove(modelIndex);
      _busy = false;
    });
    if (_controller.text.isEmpty) {
      _controller.text = text;
      _controller.selection =
          TextSelection.collapsed(offset: _controller.text.length);
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(lost ? s.connectionLost : (message ?? s.sendFailedShort)),
    ));
  }

  Future<void> _clearHistory() async {
    final res = await ApiService.delete('/api/chat/history');
    if (!mounted) return;
    if (res.success) {
      setState(() {
        _messages = [];
        _recipeEmbeds = {};
        _animateFrom = 0;
      });
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 1),
      content: Text(context.s.copiedLabel),
    ));
  }

  Widget _buildRecipeEmbedCard(Map<String, dynamic> recipe) {
    const fallbackAsset = 'image/jagung_bowl.png';
    final id = recipe['_id']?.toString();
    final title = recipe['title']?.toString() ?? 'Resep';
    final imageUrl = recipe['image_url']?.toString();
    final cal = recipe['nutrition_info'] is Map
        ? (recipe['nutrition_info'] as Map)['calories']?.toString()
        : '0';
    final prep = recipe['prep_time'] ?? 0;
    final cook = recipe['cook_time'] ?? 0;
    Widget fallback() =>
        Image.asset(fallbackAsset, width: 56, height: 56, fit: BoxFit.cover);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: context.softShadow,
      ),
      child: Material(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: imageUrl != null && imageUrl.isNotEmpty
                ? NetImage(imageUrl,
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => fallback())
                : fallback(),
          ),
          title: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary)),
          subtitle: Text(context.s.recipeMeta(cal, prep + cook),
              style: TextStyle(color: context.colors.textSecondary)),
          trailing: Icon(Icons.chevron_right_rounded,
              color: context.colors.textDisabled),
          onTap: id == null
              ? null
              : () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => MasakanPage(recipeId: id)),
                  ),
        ),
      ),
    );
  }

  Widget _entry(int index, Widget child) {
    if (index < _animateFrom) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey('in-$index'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: c),
      ),
      child: child,
    );
  }

  Widget _buildMessage(int index) {
    final m = _messages[index];
    final content = m['content']?.toString() ?? '';
    final maxW = MediaQuery.of(context).size.width * 0.8;

    if (m['role'] == 'user') {
      return _entry(
        index,
        Align(
          alignment: Alignment.centerRight,
          child: GestureDetector(
            onLongPress: () => _copy(content),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10, left: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              constraints: BoxConstraints(maxWidth: maxW),
              decoration: const BoxDecoration(
                color: _brand,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(18),
                  topRight: Radius.circular(18),
                  bottomLeft: Radius.circular(18),
                  bottomRight: Radius.circular(4),
                ),
              ),
              child: Text(content,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 14.5, height: 1.35)),
            ),
          ),
        ),
      );
    }

    final embeds = _recipeEmbeds[index];
    final waiting = content.isEmpty && _busy && index == _messages.length - 1;
    return _entry(
      index,
      Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10, right: 32),
          constraints: BoxConstraints(maxWidth: maxW),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onLongPress: content.isEmpty ? null : () => _copy(content),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(4),
                        topRight: Radius.circular(18),
                        bottomLeft: Radius.circular(18),
                        bottomRight: Radius.circular(18),
                      ),
                      boxShadow: context.softShadow,
                    ),
                    child: waiting
                        ? const _TypingDots()
                        : MarkdownBody(
                            data: content,
                            shrinkWrap: true,
                            styleSheet: MarkdownStyleSheet(
                              p: TextStyle(
                                  fontSize: 14.5,
                                  color: context.colors.textPrimary,
                                  height: 1.45),
                              listBullet: TextStyle(
                                  fontSize: 14.5,
                                  color: context.colors.textPrimary),
                              strong: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: context.colors.textPrimary),
                            ),
                          ),
                  ),
                ),
              ),
              if (embeds != null && embeds.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final r in embeds) _buildRecipeEmbedCard(r),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty() {
    final s = context.s;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      children: [
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: _brand.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.restaurant_menu_rounded,
                size: 40, color: _brand),
          ),
        ),
        const SizedBox(height: 16),
        Text(s.chefIntro,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: context.colors.textPrimary)),
        const SizedBox(height: 6),
        Text(s.askAnythingCooking,
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 14, color: context.colors.textSecondary)),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in s.chefSuggestions)
              ActionChip(
                label: Text(q),
                avatar: const Icon(Icons.auto_awesome_rounded,
                    size: 16, color: _brand),
                backgroundColor: context.colors.surface,
                side: BorderSide(color: context.colors.border),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
                onPressed: () => _sendMessage(q),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return ValueListenableBuilder<bool>(
      valueListenable: OfflineManager.isOffline,
      builder: (context, offline, _) => Scaffold(
        backgroundColor: context.colors.background,
        appBar: AppBar(
          title: const Text('SmartChef'),
          backgroundColor: context.colors.surface,
          foregroundColor: context.colors.textPrimary,
          elevation: 0,
          actions: [
            if (_messages.isNotEmpty && !offline)
              IconButton(
                tooltip: s.clearHistoryTitle,
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy
                    ? null
                    : () => showDialog(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(s.clearHistoryTitle),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: Text(s.cancel)),
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _clearHistory();
                                },
                                child: Text(s.delete),
                              ),
                            ],
                          ),
                        ),
              ),
          ],
        ),
        body: offline
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(s.chefOffline,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.textSecondary)),
                ),
              )
            : Column(
                children: [
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _messages.isEmpty
                            ? _buildEmpty()
                            : ListView.builder(
                                controller: _scrollController,
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 16, 16, 8),
                                itemCount: _messages.length,
                                itemBuilder: (_, i) => _buildMessage(i),
                              ),
                  ),
                  _buildComposer(),
                ],
              ),
      ),
    );
  }

  Widget _buildComposer() {
    final canSend = _controller.text.trim().isNotEmpty && !_busy;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _inputFocus,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                decoration: InputDecoration(
                  hintText: context.s.typeMessage,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  filled: true,
                  fillColor: context.colors.surfaceVariant,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedScale(
              scale: canSend || _busy ? 1 : 0.9,
              duration: const Duration(milliseconds: 150),
              child: IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: _brand,
                  disabledBackgroundColor: _brand.withValues(alpha: 0.35),
                  minimumSize: const Size(48, 48),
                ),
                onPressed: canSend ? () => _sendMessage() : null,
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _busy
                      ? const SizedBox(
                          key: ValueKey('busy'),
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.arrow_upward_rounded,
                          key: ValueKey('send'), color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three bouncing dots shown while SmartChef is thinking.
class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.colors.textSecondary;
    return SizedBox(
      height: 20,
      width: 42,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var i = 0; i < 3; i++)
              Transform.translate(
                offset: Offset(
                    0,
                    -4 *
                        math.max(
                            0, math.sin((_c.value * 2 * math.pi) - i * 0.9))),
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color.withValues(
                        alpha: 0.45 +
                            0.4 *
                                math.max(
                                    0,
                                    math.sin(
                                        _c.value * 2 * math.pi - i * 0.9))),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
