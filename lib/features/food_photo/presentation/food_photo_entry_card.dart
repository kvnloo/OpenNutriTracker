import 'package:flutter/material.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:opennutritracker/features/food_photo/presentation/food_photo_screen.dart';

/// Home entry to photo logging. Sits under the "What should I eat?" card.
class FoodPhotoEntryCard extends StatelessWidget {
  const FoodPhotoEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: Dimens.spacing16,
        vertical: Dimens.spacing8,
      ),
      child: ListTile(
        key: const Key('food-photo-entry'),
        leading: const Icon(Icons.photo_camera),
        title: const Text('Log from a photo'),
        subtitle: const Text(
          'A kcal range from the photo; measure to narrow it. Read on your Studio.',
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const FoodPhotoScreen()),
        ),
      ),
    );
  }
}
