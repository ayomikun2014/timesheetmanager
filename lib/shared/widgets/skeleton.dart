import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import 'custom_card.dart';

/// Sweeps a soft highlight across its subtree to signal "content is coming".
///
/// One controller drives the whole subtree, so a page full of [SkeletonBox]
/// placeholders costs a single animation rather than one per placeholder.
class Shimmer extends StatefulWidget {
  final Widget child;

  const Shimmer({super.key, required this.child});

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            // Slide a translucent white band left-to-right across the bounds.
            final travel = bounds.width * 2;
            final start = -bounds.width + travel * _controller.value;
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                Colors.white.withValues(alpha: 0.0),
                Colors.white.withValues(alpha: 0.55),
                Colors.white.withValues(alpha: 0.0),
              ],
              stops: const [0.35, 0.5, 0.65],
            ).createShader(
              Rect.fromLTWH(start, 0, bounds.width, bounds.height),
            );
          },
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// A neutral placeholder block. Sizing mirrors the real content it stands in
/// for, so the layout doesn't jump when the data arrives.
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppTheme.cardBorder,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A single placeholder text line. [widthFactor] keeps lines ragged so the
/// block reads as text rather than a solid slab.
class SkeletonLine extends StatelessWidget {
  final double widthFactor;
  final double height;

  const SkeletonLine({super.key, this.widthFactor = 1, this.height = 12});

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: SkeletonBox(height: height, radius: 6),
    );
  }
}

/// Whole-page placeholder used while a section mounts or its data loads.
///
/// Composed from the same building blocks the real screens use — a gradient
/// hero, a row of stat tiles and a table — so the transition to real content
/// is a swap of detail rather than a change of shape.
class AppPageSkeleton extends StatelessWidget {
  final bool hero;
  final int statTiles;
  final bool table;
  final int tableRows;

  const AppPageSkeleton({
    super.key,
    this.hero = true,
    this.statTiles = 4,
    this.table = true,
    this.tableRows = 6,
  });

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hero) ...[
              Container(
                height: 118,
                decoration: BoxDecoration(
                  color: AppTheme.cardBorder,
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (statTiles > 0) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth > 1100
                      ? 4
                      : (constraints.maxWidth > 650 ? 2 : 1);
                  return GridView.count(
                    crossAxisCount: columns,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: 128,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    children: List.generate(
                      statTiles,
                      (_) => const _SkeletonStatTile(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),
            ],
            if (table)
              CustomCard(
                hoverable: false,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SkeletonLine(widthFactor: 0.34, height: 15),
                    const SizedBox(height: 16),
                    for (int i = 0; i < tableRows; i++) ...[
                      if (i > 0) const SizedBox(height: 14),
                      Row(
                        children: [
                          const SkeletonBox(width: 16, height: 16, radius: 5),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SkeletonLine(widthFactor: 0.45),
                                const SizedBox(height: 6),
                                SkeletonLine(
                                  widthFactor: i.isEven ? 0.7 : 0.58,
                                  height: 10,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          const SkeletonBox(width: 52, height: 12, radius: 6),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonStatTile extends StatelessWidget {
  const _SkeletonStatTile();

  @override
  Widget build(BuildContext context) {
    return CustomCard(
      hoverable: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const SkeletonBox(width: 34, height: 34, radius: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SkeletonBox(width: 74, height: 20, radius: 6),
              const SizedBox(height: 7),
              const SkeletonLine(widthFactor: 0.62, height: 10),
              const SizedBox(height: 5),
              const SkeletonLine(widthFactor: 0.44, height: 9),
            ],
          ),
        ],
      ),
    );
  }
}
