import 'package:lanis/fork/crash_redact.dart';
import 'package:lanis/fork/l10n/emergency_text.dart';
import 'package:flutter/material.dart';
import 'package:lanis/generated/l10n.dart';
import 'package:lanis/utils/safe_launch.dart';

import 'package:liblanis/liblanis.dart';

import '../utils/mono_text_viewer.dart';
import 'package:lanis/fork_identity.dart';

class AppletErrorView extends StatelessWidget {
  final Exception error;
  final void Function()? retry;
  final bool showAppBar;
  final StackTrace? stack;

  const AppletErrorView({
    super.key,
    required this.error,
    this.showAppBar = false,
    this.retry,
    this.stack,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showAppBar) ...[AppBar(), Spacer()],
        Icon(
          error is! NoConnectionException
              ? Icons.warning_rounded
              : Icons.wifi_off_rounded,
          size: 60,
        ),
        const SizedBox(height: 16.0),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10.0),
          child: Text(
            error is! NoConnectionException
                ? AppLocalizations.of(context).errorOccurred
                : AppLocalizations.of(context).noInternetConnection2,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 16.0),
        if (retry != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilledButton(
                onPressed: retry,
                child: Text(AppLocalizations.of(context).tryAgain),
              ),
            ],
          ),
        if (error is! NoConnectionException) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton(
                onPressed: () {
                  safeLaunchUrl(Uri.parse(forkIssuesUrl), context: context);
                },
                child: const Text("GitHub"),
              ),
            ],
          ),
        ],
        if (stack != null) ...[
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => MonoTextViewer(
                        // Fork: geschwärzt (crash_redact.dart, Nachprüfung
                        // 9562).
                        report: redactCrashReport("$error\n\n$stack"),
                        title: EmergencyText.technicalDetails.text(),
                        fileNameStart: "stack_trace_applet",
                      ),
                    ),
                  );
                },
                child: Text(EmergencyText.technicalDetails.text()),
              ),
            ],
          ),
        ],
        if (showAppBar) Spacer(),
      ],
    );
  }
}

// test weather the exeptoin stack is present here...
