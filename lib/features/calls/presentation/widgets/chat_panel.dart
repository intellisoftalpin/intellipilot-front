import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/calls/presentation/widgets/participants_panel.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The in-call chat: everything said so far, and a box to add to it.
class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key});

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    final failure = await context.read<CallCubit>().sendChat(text);
    if (!mounted) return;
    setState(() => _sending = false);
    if (failure == null) {
      _text.clear();
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text(callFailureMessage(t, failure))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final cubit = context.read<CallCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CallPanelHeader(
          title: t.callChatTitle,
          onClose: () => cubit.togglePanel(CallPanel.chat),
        ),
        const Divider(height: 1),
        Expanded(
          child: BlocConsumer<CallCubit, CallViewState>(
            listenWhen: (a, b) => a.chat.length != b.chat.length,
            listener: (_, _) => _scrollToEnd(),
            buildWhen: (a, b) => a.chat != b.chat || a.identity != b.identity,
            builder: (context, s) {
              if (s.chat.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      t.callChatEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                );
              }
              return ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: s.chat.length,
                itemBuilder: (context, i) => ChatMessageView(
                  message: s.chat[i],
                  mine: s.chat[i].identity == s.identity,
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('call-chat-input'),
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: kCallChatMaxLength,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => unawaited(_send()),
                  decoration: InputDecoration(
                    hintText: t.callChatHint,
                    counterText: '',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                key: const Key('call-chat-send'),
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
                tooltip: t.actionSend,
                onPressed: _sending ? null : () => unawaited(_send()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One chat message: who, when (local time) and what.
class ChatMessageView extends StatelessWidget {
  const ChatMessageView({required this.message, required this.mine, super.key});

  final CallChatMessage message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final time = TimeOfDay.fromDateTime(message.sentAt.toLocal());
    final when = MaterialLocalizations.of(context).formatTimeOfDay(
      time,
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  mine ? t.callYouSuffix(message.name) : message.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                when,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          SelectableText(message.text),
        ],
      ),
    );
  }
}
