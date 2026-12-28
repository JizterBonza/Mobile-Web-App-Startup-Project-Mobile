import 'package:flutter/material.dart';

List<Map<String, dynamic>> filterBreederPosts(
  List<Map<String, dynamic>> posts,
  String query,
) {
  final search = query.trim().toLowerCase();
  if (search.isEmpty) return posts;

  return posts.where((post) {
    final author = post['author'];
    final breeder = post['breeder'];
    return [
      if (author is Map) author['name'],
      post['authorName'],
      post['author_name'],
      breeder is Map ? breeder['name'] : breeder,
      post['title'],
      post['body'],
      post['description'],
      post['details'],
    ].whereType<String>().any((value) => value.toLowerCase().contains(search));
  }).toList();
}

class BreederNewsfeedSearchField extends StatelessWidget {
  const BreederNewsfeedSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(20),
      borderSide: BorderSide.none,
    );
    return SizedBox(
      height: 36,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Search posts',
          hintStyle: TextStyle(fontSize: 12, color: Colors.grey[500]),
          prefixIcon: Icon(Icons.search, size: 16, color: Colors.grey[500]),
          prefixIconConstraints: const BoxConstraints(minWidth: 34),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear post search',
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: const Icon(Icons.close, size: 16),
                ),
          suffixIconConstraints: const BoxConstraints(minWidth: 36),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          filled: true,
          fillColor: Colors.white,
          border: border,
          enabledBorder: border,
          focusedBorder: border,
        ),
      ),
    );
  }
}
