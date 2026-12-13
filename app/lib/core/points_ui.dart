import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'models.dart';
import 'router.dart';
import 'theme.dart';
import 'widgets.dart';

PointsAward? _pendingAward;

/// Parks what an action just earned so the page it navigates to can present it (see [showPendingAward]).
///
/// A dialog pushed right before a go_router page replacement is removed together with the page it sits on,
/// so the destination page shows it instead: the caller refreshes achievements, parks the award and
/// navigates; the destination calls [showPendingAward] in its first frame.
void setPendingAward(PointsAward? award) => _pendingAward = (award == null || award.isEmpty) ? null : award;

/// Called by destination pages (place detail, write review) in a post-frame callback.
Future<void> showPendingAward(BuildContext context) async {
  final award = _pendingAward;
  if (award == null) return;
  _pendingAward = null;
  if (!context.mounted) return;
  await showAwardDialog(award, router: GoRouter.of(context));
}

/// Shows what an action just earned on top of the current page.
///
/// A new title or badge gets a congratulation dialog (the call returns when it is closed), plain points
/// get a "+N 分" toast, nothing gets nothing.
Future<void> showAwardDialog(PointsAward? award, {required GoRouter router}) async {
  final a = award;
  if (a == null || a.isEmpty) return;
  final root = rootNavigatorKey.currentContext;
  if (root == null || !root.mounted) return;
  if (a.newTitles.isEmpty && a.newBadges.isEmpty) {
    if (a.granted != 0) toast(root, a.granted > 0 ? '+${a.granted} 分 · ${_summary(a)}' : '${a.granted} 分');
    return;
  }
  await showDialog<void>(
    context: root,
    builder: (ctx) => AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🎉', style: TextStyle(fontSize: 44)),
          const SizedBox(height: 8),
          for (final t in a.newTitles)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('获得称号「$t」', textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: XZColors.ink)),
            ),
          for (final b in a.newBadges)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${b['emoji'] ?? '🏅'} 获得徽章「${b['name']}」${(b['note'] ?? '').toString().isEmpty ? '' : ' · ${b['note']}'}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: XZColors.primaryDark),
              ),
            ),
          if (a.granted != 0) ...[
            const SizedBox(height: 10),
            Text(a.granted > 0 ? '+${a.granted} 分' : '${a.granted} 分', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: XZColors.primary)),
            Text('当前 ${a.total} 分', style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
            const SizedBox(height: 6),
            Text(_summary(a), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Colors.black45)),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('好的')),
        FilledButton(
          onPressed: () {
            Navigator.pop(ctx);
            router.push('/me/achievements');
          },
          child: const Text('查看我的成就'),
        ),
      ],
    ),
  );
}

String _summary(PointsAward a) {
  final parts = <String>[];
  for (final e in a.events) {
    final d = (e['delta'] as num?)?.toInt() ?? 0;
    if (d == 0) continue;
    parts.add('${e['text'] ?? ''} ${d > 0 ? '+' : ''}$d');
  }
  return parts.isEmpty ? '积分已更新' : parts.join(' · ');
}
