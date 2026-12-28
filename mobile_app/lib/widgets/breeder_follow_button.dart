import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../provider/klasrum_provider.dart';
import '../services/api_service.dart';
import '../utils/auth_guard.dart';
import '../utils/snackbar_helper.dart';

class BreederFollowButton extends StatelessWidget {
  const BreederFollowButton({
    super.key,
    required this.breederId,
    required this.isFollowing,
    required this.canFollow,
  });

  final Object? breederId;
  final Object? isFollowing;
  final Object? canFollow;

  @override
  Widget build(BuildContext context) {
    final id = breederId?.toString().trim();
    final initial = isFollowing;
    if (id == null || id.isEmpty || initial is! bool || canFollow != true) {
      return const SizedBox.shrink();
    }
    final (following, busy) = context.select<KlasrumProvider?, (bool?, bool)>(
      (provider) => (
        provider?.breederFollow(id),
        provider?.isUpdatingFollow(id) ?? false
      ),
    );
    final followed = following ?? initial;
    final provider = context.read<KlasrumProvider?>();
    final action = followed ? 'Unfollow breeder' : 'Follow breeder';
    return Tooltip(
      message: action,
      child: TextButton(
        onPressed: busy || provider == null
            ? null
            : () async {
                final revision = ApiService.sessionRevision;
                if (!await requireAuth(context) ||
                    !context.mounted ||
                    revision != ApiService.sessionRevision) {
                  return;
                }
                try {
                  await provider.setBreederFollowed(id, followed: !followed);
                } catch (error) {
                  if (context.mounted &&
                      revision == ApiService.sessionRevision) {
                    SnackbarHelper.showError(
                      context,
                      error is FormatException
                          ? error.message
                          : 'Unable to update the follow. Please try again.',
                    );
                  }
                }
              },
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 7),
          textStyle: const TextStyle(fontSize: 11),
        ),
        child: Text(busy ? 'Updating…' : (followed ? 'Following' : 'Follow')),
      ),
    );
  }
}
