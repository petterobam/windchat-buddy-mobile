import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../meetings/meeting_api.dart';
import '../../meetings/meeting_providers.dart';
import '../../meetings/meeting_session.dart';
import '../../windchat/mobile_product_state.dart';
import '../../windchat/windchat_auth.dart';
import '../theme/app_icons.dart';
import '../windchat/windchat_login_page.dart';

class MeetingCompanionPage extends ConsumerStatefulWidget {
  const MeetingCompanionPage({super.key, required this.onMenu, required this.onClose});

  final VoidCallback onMenu;
  final VoidCallback onClose;

  @override
  ConsumerState<MeetingCompanionPage> createState() => _MeetingCompanionPageState();
}

class _MeetingCompanionPageState extends ConsumerState<MeetingCompanionPage> {
  Future<List<MeetingInfo>> _meetings = Future.value(const []);
  MeetingSession? _session;
  OverlayEntry? _captionOverlay;
  String? _openingTitle;
  String? _loadedForUser;

  Future<List<MeetingInfo>> _loadMeetings() async => ref.read(meetingApiProvider).listMeetings();

  Future<({String deviceId, String installationId})> _identity() async {
    final identity = await ref.read(mobileIdentityStoreProvider).readOrCreate();
    return (deviceId: identity.deviceId, installationId: identity.installationId);
  }

  Future<void> _openMeeting(MeetingInfo meeting) async {
    if (meeting.isEnded) {
      _notice(_text(context, '会议已结束，可在桌面端查看存档。', 'This meeting has ended. Open the archive on desktop.'));
      return;
    }
    setState(() => _openingTitle = meeting.title);
    try {
      final identity = await _identity();
      final session = MeetingSession(api: ref.read(meetingApiProvider));
      await session.joinMeeting(meeting.id, deviceId: identity.deviceId, installationId: identity.installationId);
      if (!mounted) {
        session.dispose();
        return;
      }
      if (session.phase == MeetingRoomPhase.failed) {
        _notice(session.error ?? _text(context, '加入会议失败', 'Could not join the meeting'));
        session.dispose();
        return;
      }
      setState(() => _session = session);
    } catch (error) {
      if (mounted) {
        _notice(error is MeetingApiException ? error.message : _text(context, '加入会议失败', 'Could not join the meeting'));
      }
    } finally {
      if (mounted) setState(() => _openingTitle = null);
    }
  }

  Future<void> _joinByCode() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_text(context, '加入会议', 'Join meeting')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: _text(context, '会议号', 'Meeting ID'), hintText: '123 456 789'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(_text(context, '取消', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(_text(context, '加入', 'Join')),
          ),
        ],
      ),
    );
    controller.dispose();
    final value = code?.trim() ?? '';
    if (value.isEmpty || !mounted) return;
    setState(() => _openingTitle = _text(context, '正在加入', 'Joining'));
    try {
      final identity = await _identity();
      final session = MeetingSession(api: ref.read(meetingApiProvider));
      await session.joinByCode(value, deviceId: identity.deviceId, installationId: identity.installationId);
      if (!mounted) {
        session.dispose();
        return;
      }
      if (session.phase == MeetingRoomPhase.failed) {
        _notice(session.error ?? _text(context, '加入会议失败', 'Could not join the meeting'));
        session.dispose();
        return;
      }
      setState(() => _session = session);
    } catch (error) {
      if (mounted) {
        _notice(error is MeetingApiException ? error.message : _text(context, '加入会议失败', 'Could not join the meeting'));
      }
    } finally {
      if (mounted) setState(() => _openingTitle = null);
    }
  }

  Future<void> _leave() async {
    _closeCaptionOverlay();
    final session = _session;
    if (session == null) return;
    await session.leave();
    session.dispose();
    if (!mounted) return;
    setState(() {
      _session = null;
      _meetings = _loadMeetings();
    });
  }

  void _toggleCaptionOverlay() {
    if (_captionOverlay != null) {
      _closeCaptionOverlay();
      return;
    }
    final session = _session;
    if (session == null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _MeetingCaptionOverlay(
        session: session,
        onClose: () {
          if (identical(_captionOverlay, entry)) _captionOverlay = null;
          entry.remove();
        },
      ),
    );
    _captionOverlay = entry;
    overlay.insert(entry);
    setState(() {});
  }

  void _closeCaptionOverlay() {
    _captionOverlay?.remove();
    _captionOverlay = null;
    if (mounted) setState(() {});
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    _closeCaptionOverlay();
    _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(windChatAuthProvider);
    final user = auth.value?.user;
    if (user == null) {
      _loadedForUser = null;
    } else if (_loadedForUser != user.id) {
      _loadedForUser = user.id;
      _meetings = _loadMeetings();
    }
    if (_session case final session?) {
      return _MeetingRoomPage(
        session: session,
        onBack: _leave,
        onMenu: widget.onMenu,
        onCaptionOverlay: _toggleCaptionOverlay,
        captionOverlayOpen: _captionOverlay != null,
      );
    }
    return MeetingHomePage(
      onMenu: widget.onMenu,
      onClose: widget.onClose,
      meetings: _meetings,
      openingTitle: _openingTitle,
      signedIn: user != null,
      onLogin: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const WindChatLoginPage())),
      onRefresh: () => setState(() => _meetings = _loadMeetings()),
      onJoinByCode: _joinByCode,
      onOpen: _openMeeting,
    );
  }
}

@visibleForTesting
class MeetingHomePage extends StatelessWidget {
  const MeetingHomePage({
    required this.onMenu,
    required this.onClose,
    required this.meetings,
    required this.openingTitle,
    required this.signedIn,
    required this.onLogin,
    required this.onRefresh,
    required this.onJoinByCode,
    required this.onOpen,
  });

  final VoidCallback onMenu;
  final VoidCallback onClose;
  final Future<List<MeetingInfo>> meetings;
  final String? openingTitle;
  final bool signedIn;
  final VoidCallback onLogin;
  final VoidCallback onRefresh;
  final VoidCallback onJoinByCode;
  final ValueChanged<MeetingInfo> onOpen;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _CompanionHeader(
              title: _text(context, '会议', 'Meetings'),
              subtitle: _text(context, '随时加入，继续听与记', 'Join, listen, and stay in the loop'),
              onMenu: onMenu,
              onClose: onClose,
            ),
            Expanded(
              child: !signedIn
                  ? _SignedOut(onLogin: onLogin)
                  : RefreshIndicator(
                      onRefresh: () async {
                        onRefresh();
                        await meetings;
                      },
                      child: FutureBuilder<List<MeetingInfo>>(
                        future: meetings,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState == ConnectionState.waiting) {
                            return const Center(child: CircularProgressIndicator());
                          }
                          if (snapshot.hasError) return _MeetingError(error: snapshot.error, onRetry: onRefresh);
                          final rows = snapshot.data ?? const <MeetingInfo>[];
                          return ListView(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                            children: [
                              _JoinCard(onJoinByCode: onJoinByCode),
                              const SizedBox(height: 18),
                              if (rows.isEmpty)
                                _EmptyMeetings(onJoinByCode: onJoinByCode)
                              else ...[
                                _SectionLabel(_text(context, '我的会议', 'My meetings')),
                                for (final meeting in rows) ...[
                                  const SizedBox(height: 8),
                                  _MeetingListTile(
                                    meeting: meeting,
                                    opening: openingTitle == meeting.title,
                                    onTap: () => onOpen(meeting),
                                  ),
                                ],
                              ],
                            ],
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeetingRoomPage extends StatelessWidget {
  const _MeetingRoomPage({
    required this.session,
    required this.onBack,
    required this.onMenu,
    required this.onCaptionOverlay,
    required this.captionOverlayOpen,
  });

  final MeetingSession session;
  final Future<void> Function() onBack;
  final VoidCallback onMenu;
  final VoidCallback onCaptionOverlay;
  final bool captionOverlayOpen;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) => Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _RoomHeader(
                title: session.meeting?.title ?? _text(context, '会议中', 'In meeting'),
                connected: session.meeting?.connectedCount ?? 0,
                muted: session.muted,
                onBack: onBack,
                onMenu: onMenu,
                onMute: session.toggleMute,
                captionOverlayOpen: captionOverlayOpen,
                onCaptionOverlay: onCaptionOverlay,
              ),
              if (session.error case final error?)
                MaterialBanner(
                  content: Text(error),
                  actions: [TextButton(onPressed: session.refresh, child: Text(_text(context, '重试', 'Retry')))],
                ),
              Expanded(
                child: session.phase == MeetingRoomPhase.joining
                    ? const Center(child: CircularProgressIndicator())
                    : _RoomBody(session: session),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoomBody extends StatefulWidget {
  const _RoomBody({required this.session});

  final MeetingSession session;

  @override
  State<_RoomBody> createState() => _RoomBodyState();
}

class _RoomBodyState extends State<_RoomBody> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return Column(
      children: [
        _AudioHero(session: session),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 0, label: Text(_text(context, '逐字稿', 'Transcript'))),
              ButtonSegment(
                value: 1,
                label: Text(_text(context, '待办 ${session.openTodoCount}', 'Todos ${session.openTodoCount}')),
              ),
              ButtonSegment(value: 2, label: Text(_text(context, '纪要', 'Notes'))),
            ],
            selected: {_tab},
            onSelectionChanged: (value) => setState(() => _tab = value.first),
            showSelectedIcon: false,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: switch (_tab) {
            1 => _TodoList(session: session),
            2 => _SummaryView(session: session),
            _ => _TranscriptList(session: session),
          },
        ),
      ],
    );
  }
}

class _TranscriptList extends StatefulWidget {
  const _TranscriptList({required this.session});

  final MeetingSession session;

  @override
  State<_TranscriptList> createState() => _TranscriptListState();
}

class _TranscriptListState extends State<_TranscriptList> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_scrollToEnd);
  }

  @override
  void dispose() {
    widget.session.removeListener(_scrollToEnd);
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    if (!_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.session.transcript;
    if (rows.isEmpty) return Center(child: Text(_text(context, '逐字稿会在这里显示', 'The transcript will appear here')));
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: rows.length,
      itemBuilder: (context, index) => _TranscriptRow(segment: rows[index]),
    );
  }
}

class _TranscriptRow extends StatelessWidget {
  const _TranscriptRow({required this.segment});

  final MeetingTranscriptSegment segment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(
              formatMeetingClock(segment.startMs),
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.54),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(segment.speakerName, style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(segment.displayText, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TodoList extends StatelessWidget {
  const _TodoList({required this.session});

  final MeetingSession session;

  @override
  Widget build(BuildContext context) {
    final rows = session.todos;
    if (rows.isEmpty) return Center(child: Text(_text(context, '还没有待办', 'No action items yet')));
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final todo = rows[index];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: CheckboxListTile(
            value: todo.done,
            onChanged: (_) => unawaited(session.toggleTodo(todo)),
            title: Text(todo.task),
            subtitle: todo.ownerLabel.isEmpty && todo.dueText.isEmpty
                ? null
                : Text(
                    [
                      if (todo.ownerLabel.isNotEmpty) todo.ownerLabel,
                      if (todo.dueText.isNotEmpty) todo.dueText,
                    ].join(' · '),
                  ),
          ),
        );
      },
    );
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView({required this.session});

  final MeetingSession session;

  @override
  Widget build(BuildContext context) {
    final summary = session.summary?.trim();
    final ready = summary != null && summary.isNotEmpty;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ready)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: () => unawaited(
                  SharePlus.instance.share(ShareParams(text: summary, subject: session.meeting?.title ?? '会议纪要')),
                ),
                icon: const Icon(AppIcons.share, size: 18),
                label: Text(_text(context, '分享纪要', 'Share notes')),
              ),
            ),
          if (ready) const SizedBox(height: 10),
          SelectableText(
            ready ? summary : _text(context, '纪要生成后会在这里显示', 'The meeting summary will appear here'),
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.55),
          ),
        ],
      ),
    );
  }
}

class _AudioHero extends StatelessWidget {
  const _AudioHero({required this.session});

  final MeetingSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meeting = session.meeting;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.colorScheme.primaryContainer.withValues(alpha: 0.86),
            theme.colorScheme.secondaryContainer.withValues(alpha: 0.55),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            child: Icon(session.muted ? AppIcons.micMuted : AppIcons.voice, size: 26),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meeting?.title ?? _text(context, '会议中', 'In meeting'),
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  session.muted
                      ? _text(context, '麦克风已关闭，正在收听', 'Muted · listening')
                      : _text(context, '麦克风已开启', 'Microphone on'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 3),
                Text(
                  _text(context, '${meeting?.connectedCount ?? 0} 人在线', '${meeting?.connectedCount ?? 0} online'),
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: session.muted ? _text(context, '开启麦克风', 'Unmute') : _text(context, '静音', 'Mute'),
            onPressed: session.toggleMute,
            icon: Icon(session.muted ? AppIcons.micMuted : AppIcons.voice),
          ),
        ],
      ),
    );
  }
}

class _RoomHeader extends StatelessWidget {
  const _RoomHeader({
    required this.title,
    required this.connected,
    required this.muted,
    required this.onBack,
    required this.onMenu,
    required this.onMute,
    required this.captionOverlayOpen,
    required this.onCaptionOverlay,
  });

  final String title;
  final int connected;
  final bool muted;
  final Future<void> Function() onBack;
  final VoidCallback onMenu;
  final VoidCallback onMute;
  final bool captionOverlayOpen;
  final VoidCallback onCaptionOverlay;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          IconButton(tooltip: _text(context, '返回', 'Back'), onPressed: onBack, icon: const Icon(AppIcons.back)),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  _text(context, '$connected 人在线', '$connected online'),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: muted ? _text(context, '开启麦克风', 'Unmute') : _text(context, '静音', 'Mute'),
            onPressed: onMute,
            icon: Icon(muted ? AppIcons.micMuted : AppIcons.voice),
          ),
          IconButton(
            tooltip: _text(context, '悬浮字幕', 'Floating captions'),
            onPressed: onCaptionOverlay,
            isSelected: captionOverlayOpen,
            icon: const Icon(AppIcons.callTranscript),
          ),
          IconButton(
            tooltip: _text(context, '会议列表', 'Meeting list'),
            onPressed: onMenu,
            icon: const Icon(AppIcons.menu),
          ),
        ],
      ),
    );
  }
}

class _CompanionHeader extends StatelessWidget {
  const _CompanionHeader({required this.title, required this.subtitle, required this.onMenu, required this.onClose});

  final String title;
  final String subtitle;
  final VoidCallback onMenu;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 64,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            IconButton(tooltip: _text(context, '返回', 'Back'), onPressed: onMenu, icon: const Icon(AppIcons.back)),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleLarge),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            IconButton(tooltip: _text(context, '关闭', 'Close'), onPressed: onClose, icon: const Icon(AppIcons.close)),
          ],
        ),
      ),
    );
  }
}

class _JoinCard extends StatelessWidget {
  const _JoinCard({required this.onJoinByCode});

  final VoidCallback onJoinByCode;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onJoinByCode,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                child: const Icon(AppIcons.call),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_text(context, '加入会议', 'Join a meeting'), style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      _text(context, '输入会议号，立即进入音频房间', 'Enter a meeting ID to join the audio room'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(AppIcons.disclosure),
            ],
          ),
        ),
      ),
    );
  }
}

class _MeetingListTile extends StatelessWidget {
  const _MeetingListTile({required this.meeting, required this.opening, required this.onTap});

  final MeetingInfo meeting;
  final bool opening;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: opening ? null : onTap,
        leading: CircleAvatar(
          backgroundColor: meeting.isLive
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surfaceContainerHighest,
          child: Icon(
            meeting.audioOnly ? AppIcons.call : AppIcons.browser,
            color: meeting.isLive ? theme.colorScheme.primary : null,
          ),
        ),
        title: Text(meeting.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            meeting.isLive
                ? _text(context, '进行中', 'Live')
                : meeting.isEnded
                ? _text(context, '已结束', 'Ended')
                : _text(context, '已安排', 'Scheduled'),
            _text(context, '${meeting.connectedCount} 人在线', '${meeting.connectedCount} online'),
            if (meeting.code.isNotEmpty) 'ID ${meeting.code}',
          ].join(' · '),
        ),
        trailing: opening
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(AppIcons.disclosure),
      ),
    );
  }
}

class _EmptyMeetings extends StatelessWidget {
  const _EmptyMeetings({required this.onJoinByCode});

  final VoidCallback onJoinByCode;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 72),
      child: Column(
        children: [
          Icon(AppIcons.call, size: 48, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(_text(context, '还没有会议', 'No meetings yet'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            _text(context, '从邀请进入，或用会议号加入', 'Open an invite or join with a meeting ID'),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onJoinByCode,
            icon: const Icon(AppIcons.call),
            label: Text(_text(context, '输入会议号', 'Enter meeting ID')),
          ),
        ],
      ),
    );
  }
}

class _SignedOut extends StatelessWidget {
  const _SignedOut({required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.account, size: 44, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 14),
            Text(_text(context, '登录后加入会议', 'Sign in to join meetings'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              _text(
                context,
                '会议、逐字稿和待办跟随你的有风账号。',
                'Meetings, transcripts, and action items follow your WindChat account.',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: onLogin, child: Text(_text(context, '登录有风账号', 'Sign in'))),
          ],
        ),
      ),
    );
  }
}

class _MeetingError extends StatelessWidget {
  const _MeetingError({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(AppIcons.error, size: 42, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 12),
            Text(
              error is MeetingApiException
                  ? (error! as MeetingApiException).message
                  : _text(context, '会议加载失败', 'Could not load meetings'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: Text(_text(context, '重试', 'Retry'))),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

class _MeetingCaptionOverlay extends StatefulWidget {
  const _MeetingCaptionOverlay({required this.session, required this.onClose});

  final MeetingSession session;
  final VoidCallback onClose;

  @override
  State<_MeetingCaptionOverlay> createState() => _MeetingCaptionOverlayState();
}

class _MeetingCaptionOverlayState extends State<_MeetingCaptionOverlay> {
  Offset _position = const Offset(16, 110);
  double _fontSize = 18;

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final width = (viewport.width - 32).clamp(220.0, 520.0);
    return Positioned(
      left: _position.dx.clamp(8.0, viewport.width - width - 8),
      top: _position.dy.clamp(60.0, viewport.height - 170),
      width: width,
      child: GestureDetector(
        onPanUpdate: (details) => setState(() => _position += details.delta),
        child: Material(
          elevation: 14,
          color: const Color(0xEE15171C),
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: AnimatedBuilder(
            animation: widget.session,
            builder: (context, _) {
              final rows = widget.session.recentCaptions;
              return Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Icon(AppIcons.callTranscript, color: Colors.white70, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text('实时字幕', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _fontSize = (_fontSize - 2).clamp(13, 30)),
                          icon: const Icon(Icons.remove, color: Colors.white70, size: 17),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => _fontSize = (_fontSize + 2).clamp(13, 30)),
                          icon: const Icon(Icons.add, color: Colors.white70, size: 17),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onClose,
                          icon: const Icon(AppIcons.close, color: Colors.white70, size: 18),
                        ),
                      ],
                    ),
                    if (rows.isEmpty)
                      const Text('等待逐字稿…', style: TextStyle(color: Colors.white, fontSize: 16))
                    else
                      for (final row in rows)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${row.speakerName}  ',
                                  style: TextStyle(color: Colors.white54, fontSize: _fontSize * 0.72),
                                ),
                                TextSpan(
                                  text: row.displayText,
                                  style: TextStyle(color: Colors.white, fontSize: _fontSize, height: 1.35),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

String formatMeetingClock(int milliseconds) {
  final seconds = milliseconds ~/ 1000;
  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
  final rest = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$rest';
}

String _text(BuildContext context, String chinese, String english) =>
    Localizations.localeOf(context).languageCode == 'en' ? english : chinese;
