import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_log.dart';
import '../data/movies.dart' show ContentMode;
import '../data/search.dart';
import '../data/search_doors.dart';
import '../data/search_filters.dart';
import 'components.dart';
import '../words/words.dart';

/// Shows one title out of [picks] at a time. Returns the one to open.
Future<SearchHit?> showSurprise(
  BuildContext context, {
  required Surprise picks,
  required bool isTV,
  required ContentMode mode,
}) => showGeneralDialog<SearchHit>(
  context: context,
  barrierDismissible: true,
  barrierLabel: tr('Close'),
  barrierColor: shade80,
  transitionDuration: KageMotion.base,
  transitionBuilder: (context, animation, _, child) =>
      FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => SafeArea(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Material(
          color: panel,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KageRadius.dialog),
            side: const BorderSide(color: line),
          ),
          child: SizedBox(
            width: isTV ? 1000 : 520,
            child: _Pick(picks: picks, isTV: isTV, mode: mode),
          ),
        ),
      ),
    ),
  ),
);

class _Pick extends StatefulWidget {
  const _Pick({required this.picks, required this.isTV, required this.mode});
  final Surprise picks;
  final bool isTV;
  final ContentMode mode;
  @override
  State<_Pick> createState() => _PickState();
}

class _PickState extends State<_Pick> {
  SearchHit? hit;
  bool busy = true, failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(pick());
  }

  Future<void> pick() async {
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final next = await widget.picks.next();
      if (mounted) setState(() => hit = next);
    } catch (caught) {
      logCaught('search', caught);
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hit = this.hit;
    if (failed || hit == null && !busy) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: failed
            ? FailureView(
                message: tr(
                  'Nothing could be picked. Check your connection and retry.',
                ),
                onRetry: pick,
                isTV: widget.isTV,
              )
            : EmptyState(
                message: tr('Nothing left to pick here.'),
                action: AppButton(
                  label: tr('Close'),
                  autofocus: true,
                  isTV: widget.isTV,
                  onPressed: () => Navigator.pop(context),
                ),
              ),
      );
    }
    final height = widget.isTV ? 560.0 : 440.0;
    if (hit == null) return SkeletonBlock(height: height);
    final side = widget.isTV ? 40.0 : 24.0;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(
            child: Align(
              alignment: Alignment.topCenter,
              child: CoverImage(
                hit.art.isEmpty ? hit.poster : hit.art,
                width: box.maxWidth,
                height: widget.isTV ? height : box.maxWidth * .68,
                banner: true,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Align(
              alignment: Alignment.bottomLeft,
              heightFactor: 1,
              child: SingleChildScrollView(
                // The shade grows with the text, so large text stays readable.
                child: Container(
                  width: box.maxWidth,
                  padding: EdgeInsets.fromLTRB(side, side * 3, side, side),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        panel.withValues(alpha: 0),
                        panel.withValues(alpha: .8),
                        panel,
                      ],
                      stops: widget.isTV
                          ? const [0, .34, .8]
                          : const [0, .26, .36],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          KanjiMark('任', size: widget.isTV ? 32 : 26),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              tr('Our pick for you'),
                              style: uiStyle(context, weight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Semantics(
                        liveRegion: true,
                        child: Heading(
                          child: Text(
                            hit.names.first,
                            key: const Key('surprise-title'),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: display.copyWith(
                              fontSize: widget.isTV ? 46 : 30,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      MetaText([
                        if (widget.mode != ContentMode.anime) hit.label,
                        if (hit.year > 0) '${hit.year}',
                        searchCategories
                            .where(hit.isIn)
                            .take(3)
                            .map((c) => c.label)
                            .join(', '),
                        if (hit.score > 0) '★ ${hit.score.toStringAsFixed(1)}',
                      ], size: widget.isTV ? 20 : 16),
                      const SizedBox(height: 20),
                      // Room for the focus ring keeps a button off the edge.
                      Transform.translate(
                        offset: const Offset(-7, 0),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            AppButton(
                              label: tr('Open'),
                              variant: ButtonVariant.primary,
                              autofocus: true,
                              isTV: widget.isTV,
                              onPressed: () => Navigator.pop(context, hit),
                            ),
                            AppButton(
                              key: const Key('surprise-another'),
                              label: tr('Pick another'),
                              isTV: widget.isTV,
                              disabledReason: busy
                                  ? tr('Picking a title.')
                                  : null,
                              onPressed: busy ? null : pick,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
