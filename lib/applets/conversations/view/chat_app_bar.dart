import 'package:flutter/material.dart';
import 'package:lanis/fork/ui/nav.dart';
import 'package:go_router/go_router.dart';
import 'package:lanis/applets/conversations/chat_pages.dart';
import 'package:lanis/fork/start.dart';
import 'package:lanis/applets/conversations/view/shared.dart';
import 'package:lanis/generated/l10n.dart';
import 'package:liblanis/liblanis.dart';

/// App bar for an open conversation, including refresh/status actions.
class ConversationsChatAppBar extends StatelessWidget {
  final String title;
  final bool refreshing;
  final ConversationSettings settings;
  final ParticipationStatistics? statistics;
  final String conversationId;

  const ConversationsChatAppBar({
    super.key,
    required this.title,
    required this.refreshing,
    required this.settings,
    required this.statistics,
    required this.conversationId,
  });

  void _leaveChat(BuildContext context) {
    // Fork: Die Unterhaltung liegt immer als eigene Seite über der neuen
    // Oberfläche; ohne Seite darunter zurück zur Startseite.
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.go(forkHomePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Fork: kein Tablet-Nebeneinander mehr – Zurück immer zeigen.
    return AppBar(
      title: Text(title),
      scrolledUnderElevation: 0.0,
      backgroundColor: Colors.transparent,
      automaticallyImplyLeading: false,
      leading: BackButton(onPressed: () => _leaveChat(context)),
      actions: [
        if (refreshing)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        if (settings.groupChat == false &&
            settings.onlyPrivateAnswers == false &&
            settings.noReply == false)
          IconButton(
            onPressed: () {
              showDialog(
                context: context,
                builder: (context) {
                  return AlertDialog(
                    icon: const Icon(Icons.groups),
                    title: Text(
                      AppLocalizations.of(
                        context,
                      ).conversationTypeName(ChatType.openChat.name),
                    ),
                    content: Text(AppLocalizations.of(context).openChatWarning),
                    actions: [
                      FilledButton(
                        onPressed: () {
                          Navigator.pop(context);
                        },
                        child: Text(AppLocalizations.of(context).ok),
                      ),
                    ],
                  );
                },
              );
            },
            icon: const Icon(Icons.warning),
          ),
        if (statistics != null)
          IconButton(
            // Fork: als eigene Seite statt Route im entfernten Lanis-Gerüst.
            // pushInTab: im Rahmen des Kontos der Unterhaltung (Familien-
            // ansicht, fork/ui/live/family.dart).
            onPressed: () => pushInTab<void>(
              context,
              (_) => ConversationStatsPage(id: conversationId, title: title),
            ),
            icon: const Icon(Icons.people),
          ),
      ],
    );
  }
}
