import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../constants/constants.dart';
import '../../../models/breeder_post_image.dart';
import '../../../services/api_service.dart';
import '../../../services/breeder_posts_service.dart';
import '../../../utils/media_url.dart';
import '../../../widgets/breeder_post_access.dart';
import '../../../widgets/breeder_post_gallery.dart';

class BreederCreatePostResult {
  const BreederCreatePostResult({required this.post, required this.isDraft});
  final Map<String, dynamic> post;
  final bool isDraft;

  // Adapt the server post for older breeder cards while retaining API fields.
  Map<String, dynamic> get cardPost => {
        ...post,
        'authorName': post['author'] is Map ? post['author']['name'] : null,
        'mediaUrl': resolveItemImageUrl(post['images']),
        'reactionCount': post['likes_count'] ?? 0,
        'commentCount': post['comments_count'] ?? 0,
        'postedLabel': post['published_at'] ?? 'Recently',
      };
}

class BreederCreatePost extends StatefulWidget {
  const BreederCreatePost({
    super.key,
    this.service,
    this.imagePicker,
    this.existingPost,
  });
  final BreederPostsService? service;
  final ImagePicker? imagePicker;
  final Map<String, dynamic>? existingPost;

  @override
  State<BreederCreatePost> createState() => _BreederCreatePostState();
}

class _BreederCreatePostState extends State<BreederCreatePost> {
  static const _ink = Color(0xFF1B2032);
  static const _muted = Color(0xFF596474);
  static const _border = Color(0xFFE2E5EA);
  static const _postBlue = Color(0xFF4053A3);
  static const _maxFormWidth = 600.0;
  static const _inputStyle = TextStyle(color: _ink, fontSize: 14, height: 1.4);

  final _formKey = GlobalKey<FormState>();
  final _titleKey = GlobalKey<FormFieldState<String>>();
  final _bodyKey = GlobalKey<FormFieldState<String>>();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _images = <({XFile file, BreederPostImage preview})>[];
  late final List<BreederPostImage> _uploadedImages;
  late final int _originalImageCount;
  late final bool _canRemoveUploadedImages;
  bool _submitting = false;
  bool _picking = false;
  bool _completed = false;
  String? _error;
  late final int _sessionRevision;

  String? get _postId => widget.existingPost?['id']?.toString();
  bool get _hasCurrentSession => _sessionRevision == ApiService.sessionRevision;
  bool get _busy => _submitting || _picking || _completed;
  int get _imageCount => _uploadedImages.length + _images.length;
  int get _remainingImageSlots => BreederPostsService.maxImages - _imageCount;

  @override
  void initState() {
    super.initState();
    _sessionRevision = ApiService.sessionRevision;
    _titleController.text = widget.existingPost?['title']?.toString() ?? '';
    _bodyController.text = widget.existingPost?['body']?.toString() ?? '';
    _uploadedImages = BreederPostImage.fromPost(
      widget.existingPost ?? const {},
      includeUnavailable: true,
    );
    _originalImageCount = _uploadedImages.length;
    final ids = _uploadedImages.map((image) => image.id).toSet();
    _canRemoveUploadedImages =
        !ids.contains(null) && ids.length == _originalImageCount;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    final slots = _remainingImageSlots;
    if (!_hasCurrentSession || _busy || slots <= 0) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _picking = true;
      _error = null;
    });
    final rejected = <String>[];
    try {
      final picker = widget.imagePicker ?? ImagePicker();
      final List<XFile> selected;
      if (slots == 1) {
        final image = await picker.pickImage(source: ImageSource.gallery);
        selected = [if (image != null) image];
      } else {
        selected = await picker.pickMultiImage(limit: slots);
      }
      for (final image in selected) {
        if (!mounted || !_hasCurrentSession) return;
        if (_remainingImageSlots <= 0) {
          rejected.add('Select up to ${BreederPostsService.maxImages} images.');
          break;
        }
        try {
          await BreederPostsService.validateImages([image]);
          if (!mounted || !_hasCurrentSession) return;
          setState(() => _images.add((
                file: image,
                preview: BreederPostImage.file(image),
              )));
        } on FormatException catch (e) {
          rejected.add('${image.name}: ${e.message}');
        }
      }
      if (mounted && rejected.isNotEmpty) {
        setState(() => _error = rejected.join('\n'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not select images. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  bool _canRemoveImage(BreederPostImage image) =>
      _canRemoveUploadedImages || !_uploadedImages.contains(image);

  bool _removeImage(int index) {
    if (!mounted ||
        !_hasCurrentSession ||
        _busy ||
        index < 0 ||
        index >= _imageCount) {
      return false;
    }
    if (index < _uploadedImages.length) {
      if (!_canRemoveUploadedImages) return false;
      setState(() => _uploadedImages.removeAt(index));
    } else {
      setState(() => _images.removeAt(index - _uploadedImages.length));
    }
    return true;
  }

  Future<void> _submit({required bool isDraft}) async {
    if (!_hasCurrentSession || _busy) return;
    if (_formKey.currentState?.validate() != true) {
      final invalid =
          _titleKey.currentState?.hasError == true ? _titleKey : _bodyKey;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final field = invalid.currentContext;
        if (field != null) {
          Scrollable.ensureVisible(
            field,
            alignment: invalid == _titleKey ? 0 : 1,
            duration: const Duration(milliseconds: 180),
          );
        }
      });
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final service = widget.service ?? BreederPostsService();
      final postId = _postId;
      final title = _titleController.text.trim();
      final body = _bodyController.text.trim();
      final status = isDraft ? 'draft' : 'published';
      final files = [for (final entry in _images) entry.file];
      final post = postId == null
          ? await service.createPost(
              title: title,
              body: body,
              status: status,
              images: files,
            )
          : await _updatePost(
              service,
              postId,
              title: title,
              body: body,
              status: status,
              images: files,
            );
      if (!mounted || !_hasCurrentSession) return;
      setState(() {
        _completed = true;
        _submitting = false;
      });
      // Allow PopScope to rebuild before returning the saved post.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context)
              .pop(BreederCreatePostResult(post: post, isDraft: isDraft));
        }
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) {
        setState(() => _error =
            'The request timed out. Check your feed before trying again.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to save post. Please try again.');
      }
    } finally {
      if (mounted && !_completed) setState(() => _submitting = false);
    }
  }

  Future<Map<String, dynamic>> _updatePost(
    BreederPostsService service,
    String id, {
    required String title,
    required String body,
    required String status,
    required List<XFile> images,
  }) async {
    final original = widget.existingPost!;
    final newTitle =
        title == original['title']?.toString().trim() ? null : title;
    final newBody = body == original['body']?.toString().trim() ? null : body;
    final newStatus = status == original['status'] ? null : status;
    final keepImageIds = _uploadedImages.length == _originalImageCount
        ? null
        : [for (final image in _uploadedImages) image.id!];
    if (newTitle == null &&
        newBody == null &&
        newStatus == null &&
        keepImageIds == null &&
        images.isEmpty) {
      return original;
    }

    final saved = await service.updatePost(
      id: id,
      title: newTitle,
      body: newBody,
      status: newStatus,
      keepImageIds: keepImageIds,
      images: images,
    );
    return {
      ...original,
      if (newTitle != null) 'title': newTitle,
      if (newBody != null) 'body': newBody,
      if (newStatus != null) 'status': newStatus,
      ...saved,
      if (saved['images'] is! List && keepImageIds != null)
        'images': [for (final image in _uploadedImages) image.serverData!]
      else if (saved['images'] == null && original.containsKey('images'))
        'images': original['images'],
    };
  }

  String? _validate(String? value, String label, int limit) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return '$label is required.';
    if (text.runes.length > limit) {
      return '$label must be at most $limit characters.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return BreederPostAccess(
      builder: (context, allowed) {
        if (allowed == true && _hasCurrentSession) {
          return _buildComposer(context);
        }
        return Scaffold(
          appBar: _buildHeader(context),
          body: Center(
            child: allowed == null
                ? const CircularProgressIndicator()
                : const Text(BreederPostsService.breederOnlyMessage),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildHeader(BuildContext context) {
    final editing = _postId != null;
    return AppBar(
      backgroundColor: Colors.white,
      foregroundColor: _ink,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      toolbarHeight: 34 + MediaQuery.textScalerOf(context).scale(30),
      leadingWidth: 64,
      titleSpacing: 0,
      leading: ModalRoute.of(context)?.canPop == true
          ? IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: _submitting ? null : () => Navigator.maybePop(context),
              icon: const CircleAvatar(
                radius: 14,
                backgroundColor: Color(0xFF5D646B),
                child: Icon(Icons.chevron_left, size: 22, color: Colors.white),
              ),
            )
          : null,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            editing ? 'Edit Post' : 'Create Post',
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
          ),
          if (!editing)
            const Text(
              'Share an update or photo with your followers',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: _muted),
            ),
        ],
      ),
    );
  }

  Widget _buildComposer(BuildContext context) {
    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        backgroundColor: AppColors.surfaceLight,
        appBar: _buildHeader(context),
        body: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final lineHeight =
                  MediaQuery.textScalerOf(context).scale(14) * 1.4;
              final writingLines = (constraints.maxHeight * .50 / lineHeight)
                  .round()
                  .clamp(7, 22);
              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _maxFormWidth),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                key: _titleKey,
                                controller: _titleController,
                                enabled: !_busy,
                                style: _inputStyle,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                textInputAction: TextInputAction.next,
                                validator: (value) =>
                                    _validate(value, 'Title', 255),
                                decoration: _fieldDecoration('Title'),
                              ),
                              const SizedBox(height: 8),
                              TextFormField(
                                key: _bodyKey,
                                controller: _bodyController,
                                enabled: !_busy,
                                minLines: writingLines,
                                maxLines: writingLines,
                                style: _inputStyle,
                                keyboardType: TextInputType.multiline,
                                textAlignVertical: TextAlignVertical.top,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                validator: (value) =>
                                    _validate(value, 'Body', 10000),
                                decoration: _fieldDecoration(
                                    'Write your content here...'),
                              ),
                              _buildMediaPicker(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        bottomNavigationBar: _buildActions(context),
      ),
    );
  }

  InputDecoration _fieldDecoration(String label) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: _border),
    );
    return InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      alignLabelWithHint: true,
      labelStyle: const TextStyle(color: _muted, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder:
          border.copyWith(borderSide: const BorderSide(color: _postBlue)),
      errorMaxLines: 2,
    );
  }

  Widget _buildMediaPicker() {
    const maxImages = BreederPostsService.maxImages;
    final editing = _postId != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 9),
        const Divider(height: 1, color: _border),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text('Additional Media',
                  style: TextStyle(
                      color: _ink, fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 8),
            Text(
              editing ? '$_imageCount of $maxImages images' : 'Optional',
              style: const TextStyle(color: _muted, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          constraints: const BoxConstraints(minHeight: 108),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F7FA),
            border: Border.all(color: _border),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Upload images',
                  style: TextStyle(color: _muted, fontSize: 13)),
              const Text(
                'Up to $maxImages JPEG, PNG, or WebP images · 5 MB each',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 11),
              ),
              const SizedBox(height: 2),
              FilledButton.icon(
                onPressed:
                    _busy || _remainingImageSlots <= 0 ? null : _pickImages,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF233887),
                  minimumSize: const Size(0, 28),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  textStyle: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 15),
                label: Text(_picking
                    ? 'Selecting images...'
                    : editing
                        ? 'Add images'
                        : 'Select files'),
              ),
            ],
          ),
        ),
        if (_imageCount > 0) ...[
          const SizedBox(height: 10),
          BreederPostGallery(
            images: [
              ..._uploadedImages,
              for (final entry in _images) entry.preview
            ],
            onRemove: _busy ? null : _removeImage,
            canRemove: _canRemoveImage,
            showAll: editing,
          ),
        ],
      ],
    );
  }

  Widget _buildActions(BuildContext context) {
    final editing = _postId != null;
    final published = editing && widget.existingPost?['status'] == 'published';
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(6));
    const minimumSize = Size(0, 42);
    const padding = EdgeInsets.symmetric(horizontal: 10, vertical: 10);
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxFormWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 96),
                      child: SingleChildScrollView(
                        child: Text(_error!,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      ),
                    ),
                  ),
                ),
              if (_submitting) const LinearProgressIndicator(color: _postBlue),
              Row(
                children: [
                  if (!published) ...[
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _busy ? null : () => _submit(isDraft: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: _muted,
                          surfaceTintColor: Colors.transparent,
                          shadowColor: const Color(0x260F172A),
                          elevation: 1,
                          side: const BorderSide(color: _border),
                          shape: shape,
                          padding: padding,
                          minimumSize: minimumSize,
                        ),
                        icon: const Icon(Icons.save_outlined, size: 17),
                        label: const Text('Save Draft',
                            textAlign: TextAlign.center),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _busy ? null : () => _submit(isDraft: false),
                      style: FilledButton.styleFrom(
                        backgroundColor: _postBlue,
                        foregroundColor: Colors.white,
                        shape: shape,
                        padding: padding,
                        minimumSize: minimumSize,
                      ),
                      icon: Icon(published ? Icons.check : Icons.publish,
                          size: 17),
                      label: Text(published
                          ? 'Save Changes'
                          : editing
                              ? 'Publish'
                              : 'Post'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
