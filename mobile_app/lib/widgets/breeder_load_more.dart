import 'package:flutter/material.dart';

class BreederLoadMore extends StatelessWidget {
  const BreederLoadMore({
    super.key,
    required this.onPressed,
    required this.isLoading,
    required this.failed,
  });

  final VoidCallback? onPressed;
  final bool isLoading;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        ),
      );
    }
    return Center(
      child: Column(
        children: [
          if (failed) const Text('Unable to load more.'),
          TextButton(
            onPressed: onPressed,
            child: Text(failed ? 'Retry loading more' : 'Load more'),
          ),
        ],
      ),
    );
  }
}
