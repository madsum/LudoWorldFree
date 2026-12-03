import 'package:flutter/material.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/constants/app_colors.dart';

class LobbyCenterGraphic extends StatelessWidget {
  const LobbyCenterGraphic({super.key, this.size = 140});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(vertical: size * 0.04),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.royalBlue.withValues(alpha: 0.2),
        border: Border.all(color: AppColors.gold, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.35),
            blurRadius: 18,
            spreadRadius: 2,
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          AppAssets.logoPng,
          width: size,
          height: size,
          cacheWidth: (size * 2).round(),
          cacheHeight: (size * 2).round(),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) => const Icon(
            Icons.casino_rounded,
            size: 80,
            color: AppColors.gold,
          ),
        ),
      ),
    );
  }
}
