import 'package:flutter/material.dart';

import '../../theme/burrow_tokens.dart';

class ScanStatusBar extends StatelessWidget {
  const ScanStatusBar({
    super.key,
    required this.completed,
    required this.total,
  });

  final int completed;
  final int total;

  @override
  Widget build(BuildContext context) {
    final text = total > 0
        ? 'Importing books… $completed / $total'
        : 'Scanning for books…';

    return Container(
      key: const Key('scan-status-bar'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      decoration: const BoxDecoration(
        color: Burrow.onboardingCard,
        border: Border(
          top: BorderSide(color: Burrow.onboardingCardBorder),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Burrow.brandGreen,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Burrow.onboardingInk,
                  ),
                ),
              ),
            ],
          ),
          if (total > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(Burrow.shapeXs),
              child: LinearProgressIndicator(
                value: completed / total,
                minHeight: 4,
                backgroundColor: Burrow.brandGreen.withValues(alpha: 0.2),
                color: Burrow.brandGreen,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
