import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/auth.dart';
import '../desktop/desktop_core.dart';
import '../services.dart';
import 'components.dart';
import '../words/words.dart';

/// Signs in to AniList or MAL, and returns once that is done or given up.
Future<void> signInTracker(
  BuildContext context,
  AppServices services,
  String service,
  bool isTV,
) async {
  final auth = services.auth;
  // Desktop signs in through the browser on the same computer; only a real
  // TV needs a phone.
  final phone = isTV && !isDesktop;
  final url = await auth.begin(service, tv: phone, desktop: isDesktop);
  var opened = true;
  if (!phone && context.mounted) {
    try {
      await auth.launch(url);
    } on LoginFailure {
      // The dialog offers the link to copy into any browser instead.
      opened = false;
    }
  }
  if (context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (context) => _LoginDialog(
        auth: auth,
        url: url,
        service: service,
        isTV: phone,
        opened: opened,
      ),
    );
  }
  await auth.cancelLogin();
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({
    required this.auth,
    required this.url,
    required this.service,
    required this.isTV,
    this.opened = true,
  });
  final AuthService auth;
  final Uri url;
  final String service;
  final bool isTV;

  /// False when the browser did not open; the link is offered to copy.
  final bool opened;
  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  bool copied = false;
  StreamSubscription<String>? subscription;
  @override
  void initState() {
    super.initState();
    subscription = widget.auth.completed.listen((s) {
      if (mounted && s == widget.service) Navigator.pop(context);
    });
  }

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Sign in to {service}', {'service': widget.service})),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.isTV)
              Container(
                color: qrPaper,
                padding: const EdgeInsets.all(12),
                child: QrImageView(
                  data: widget.url.toString(),
                  size: 260,
                  backgroundColor: qrPaper,
                ),
              ),
            if (widget.isTV && widget.auth.loginCode != null) ...[
              const SizedBox(height: 12),
              Text(
                tr('Check code {code}', {'code': widget.auth.loginCode}),
                key: const Key('login-check-code'),
                style: mono.copyWith(fontSize: 26, color: fgBright),
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Only finish on your phone if its page shows this same code.',
                ),
                style: uiStyle(context, size: 15, color: muted),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              widget.isTV
                  ? tr(
                      'Scan with your phone. Keep both devices on the same home network, then finish sign in on the page.',
                    )
                  : widget.opened
                  ? tr(
                      'Finish sign in in your browser. Return here after approval.',
                    )
                  : tr(
                      "Your browser didn't open. Copy the link, paste it into a "
                      'browser on this computer and finish sign in there.',
                    ),
              style: uiStyle(context),
            ),
            if (!widget.isTV)
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () async {
                      try {
                        await widget.auth.launch(widget.url);
                      } on LoginFailure {
                        /* Copy link still works. */
                      }
                    },
                    child: Text(tr('Open browser')),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: widget.url.toString()),
                      );
                      if (mounted) setState(() => copied = true);
                    },
                    child: Text(copied ? tr('Copied') : tr('Copy link')),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        autofocus: true,
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
    ],
  );
}
