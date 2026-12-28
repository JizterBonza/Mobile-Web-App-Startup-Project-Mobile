import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/breeder_posts_service.dart';

class BreederPostAccess extends StatefulWidget {
  const BreederPostAccess({super.key, required this.builder});

  final Widget Function(BuildContext context, bool? allowed) builder;

  @override
  State<BreederPostAccess> createState() => _BreederPostAccessState();
}

class _BreederPostAccessState extends State<BreederPostAccess> {
  late Future<bool> _access;

  @override
  void initState() {
    super.initState();
    _access = BreederPostsService.canManagePosts();
    ApiService.sessionChanges.addListener(_refreshAccess);
  }

  void _refreshAccess() {
    final access = BreederPostsService.canManagePosts();
    setState(() {
      _access = access;
    });
  }

  @override
  void dispose() {
    ApiService.sessionChanges.removeListener(_refreshAccess);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _access,
      builder: (context, snapshot) => widget.builder(
        context,
        snapshot.connectionState == ConnectionState.done
            ? snapshot.data ?? false
            : null,
      ),
    );
  }
}
