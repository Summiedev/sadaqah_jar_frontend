import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/theme/theme_extensions.dart';
import '../../features/journey/book_reader_screen.dart';
import '../../services/backend_api.dart';
import 'package:sadaqah_jar/core/theme/mizan_fonts.dart';
import '../../widgets/mizan_network_image.dart';

/// Book studio: a calm, guided workspace for preparing books for the library.
///
/// Each book card makes the next step obvious (draft vs published, whether a
/// reading file exists), and the editor groups details, cover, reading file
/// and publishing into clear steps instead of one crowded form.
class AdminBooksScreen extends StatefulWidget {
  const AdminBooksScreen({super.key});

  @override
  State<AdminBooksScreen> createState() => _AdminBooksScreenState();
}

class _AdminBooksScreenState extends State<AdminBooksScreen> {
  late Future<AdminBookPage> _future = _load();
  final Map<int, String> _busyBooks = {};
  final TextEditingController _searchController = TextEditingController();
  String _publicationFilter = 'all';
  String _sort = 'recent';

  Future<AdminBookPage> _load() async {
    const pageSize = 200;
    var offset = 0;
    var total = 0;
    final books = <AdminBookRecord>[];
    do {
      final page = await BackendApi.instance.getAdminBooks(
        limit: pageSize,
        offset: offset,
      );
      total = page.total;
      books.addAll(page.data);
      if (page.data.isEmpty) break;
      offset += page.data.length;
    } while (books.length < total);
    return AdminBookPage(
      total: total,
      limit: books.length,
      offset: 0,
      data: books,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _openForm({AdminBookRecord? book}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BookEditorSheet(book: book),
    );
    if (saved == true && mounted) _refresh();
  }

  Future<void> _replaceFile(AdminBookRecord book, String format) async {
    final extensions =
        format == 'images' ? const ['jpg', 'jpeg', 'png'] : <String>[format];
    final selection = await FilePicker.platform.pickFiles(
      withData: true,
      allowMultiple: format == 'images',
      type: FileType.custom,
      allowedExtensions: extensions,
    );
    if (selection == null) return;
    setState(
      () =>
          _busyBooks[book.id] =
              format == 'images'
                  ? 'Uploading page images...'
                  : 'Uploading ${format.toUpperCase()}...',
    );
    try {
      if (format == 'images') {
        final files =
            selection.files
                .where((file) => file.bytes != null)
                .map(
                  (file) =>
                      PickedUploadFile(filename: file.name, bytes: file.bytes!),
                )
                .toList();
        if (files.isEmpty) throw Exception('No page images selected');
        await BackendApi.instance.uploadAdminBookPages(
          bookId: book.id,
          files: files,
        );
      } else {
        final file = selection.files.single;
        if (file.bytes == null) throw Exception('Could not read selected file');
        await BackendApi.instance.uploadAdminBookFile(
          bookId: book.id,
          bytes: file.bytes!,
          filename: file.name,
        );
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Reading file updated.')));
        _refresh();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              backendErrorMessage(e, fallback: 'Could not update book file.'),
            ),
            backgroundColor: context.colors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyBooks.remove(book.id));
    }
  }

  Future<void> _delete(AdminBookRecord book) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text(
              'Delete book?',
              style: TextStyle(
                fontFamily: MizanFonts.serif,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: Text(
              book.published
                  ? '“${book.title}” is published. Deleting it removes it from readers immediately.'
                  : 'Delete “${book.title}”? This cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                  backgroundColor: context.colors.error,
                ),
                child: const Text('Delete'),
              ),
            ],
          ),
    );
    if (confirm != true) return;
    try {
      await BackendApi.instance.deleteAdminBook(book.id);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Book deleted.')));
        _refresh();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              backendErrorMessage(error, fallback: 'Could not delete book.'),
            ),
            backgroundColor: context.colors.error,
          ),
        );
      }
    }
  }

  Future<void> _openPreview(AdminBookRecord book) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) =>
                BookReaderScreen(book: book.asBookRead(), adminPreview: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text(
          'Book studio',
          style: TextStyle(
            fontFamily: MizanFonts.serif,
            fontWeight: FontWeight.w700,
          ),
        ),
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh books',
          ),
        ],
      ),
      body: FutureBuilder<AdminBookPage>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Center(
              child: CircularProgressIndicator(color: colors.primary),
            );
          }
          if (snapshot.hasError) {
            return _EmptyState(
              icon: Icons.error_outline_rounded,
              title: 'Could not load books',
              body: _adminBookError(snapshot.error),
              actionLabel: 'Try again',
              onAction: _refresh,
            );
          }
          final books = snapshot.data?.data ?? [];
          if (books.isEmpty) {
            return _EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'Start your shelf',
              body:
                  'Add a title, upload its reading file, then publish it when it is ready for readers.',
              actionLabel: 'Add your first book',
              onAction: () => _openForm(),
            );
          }
          final query = _searchController.text.trim().toLowerCase();
          final filteredBooks =
              books.where((book) {
                final matchesQuery =
                    query.isEmpty ||
                    book.title.toLowerCase().contains(query) ||
                    book.author.toLowerCase().contains(query) ||
                    book.category.toLowerCase().contains(query);
                final matchesStatus =
                    _publicationFilter == 'all' ||
                    (_publicationFilter == 'published' && book.published) ||
                    (_publicationFilter == 'draft' && !book.published);
                return matchesQuery && matchesStatus;
              }).toList();
          filteredBooks.sort((a, b) {
            switch (_sort) {
              case 'title':
                return a.title.toLowerCase().compareTo(b.title.toLowerCase());
              case 'oldest':
                return a.id.compareTo(b.id);
              default:
                return b.id.compareTo(a.id);
            }
          });
          final publishedCount = books.where((book) => book.published).length;
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              final twoColumns = constraints.maxWidth >= 760;
              final horizontal = wide ? 28.0 : 18.0;
              return ListView(
                padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 110),
                children: [
                  Text(
                    'Shape the library',
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontFamily: MizanFonts.serif,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${books.length} book${books.length == 1 ? '' : 's'} · '
                    '$publishedCount published · '
                    '${books.length - publishedCount} draft${books.length - publishedCount == 1 ? '' : 's'}',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'Search by title, author, or category',
                      filled: true,
                      fillColor: colors.surfaceElevated,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: colors.borderSubtle),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              _FilterChip(
                                label: 'All',
                                selected: _publicationFilter == 'all',
                                onTap:
                                    () => setState(
                                      () => _publicationFilter = 'all',
                                    ),
                              ),
                              const SizedBox(width: 8),
                              _FilterChip(
                                label: 'Published',
                                selected: _publicationFilter == 'published',
                                onTap:
                                    () => setState(
                                      () => _publicationFilter = 'published',
                                    ),
                              ),
                              const SizedBox(width: 8),
                              _FilterChip(
                                label: 'Drafts',
                                selected: _publicationFilter == 'draft',
                                onTap:
                                    () => setState(
                                      () => _publicationFilter = 'draft',
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PopupMenuButton<String>(
                        initialValue: _sort,
                        tooltip: 'Sort books',
                        onSelected: (value) => setState(() => _sort = value),
                        itemBuilder:
                            (_) => const [
                              PopupMenuItem(
                                value: 'recent',
                                child: Text('Newest first'),
                              ),
                              PopupMenuItem(
                                value: 'title',
                                child: Text('Title A–Z'),
                              ),
                              PopupMenuItem(
                                value: 'oldest',
                                child: Text('Oldest first'),
                              ),
                            ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.borderSubtle),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.swap_vert_rounded,
                                size: 18,
                                color: colors.iconSecondary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                switch (_sort) {
                                  'title' => 'Title',
                                  'oldest' => 'Oldest',
                                  _ => 'Newest',
                                },
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (filteredBooks.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 36),
                      child: _EmptyState(
                        icon: Icons.search_off_rounded,
                        title: 'No matching books',
                        body: 'Try another search or switch the filter.',
                      ),
                    )
                  else if (twoColumns)
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 14,
                            mainAxisExtent: 296,
                          ),
                      itemCount: filteredBooks.length,
                      itemBuilder: (context, index) {
                        final book = filteredBooks[index];
                        return _BookCard(
                          book: book,
                          busyMessage: _busyBooks[book.id],
                          onEdit: () => _openForm(book: book),
                          onPreview: () => _openPreview(book),
                          onDelete: () => _delete(book),
                          onReplacePdf: () => _replaceFile(book, 'pdf'),
                          onReplaceEpub: () => _replaceFile(book, 'epub'),
                          onReplaceImages: () => _replaceFile(book, 'images'),
                        );
                      },
                    )
                  else
                    Column(
                      children: [
                        for (final book in filteredBooks)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: _BookCard(
                              book: book,
                              busyMessage: _busyBooks[book.id],
                              onEdit: () => _openForm(book: book),
                              onPreview: () => _openPreview(book),
                              onDelete: () => _delete(book),
                              onReplacePdf: () => _replaceFile(book, 'pdf'),
                              onReplaceEpub: () => _replaceFile(book, 'epub'),
                              onReplaceImages:
                                  () => _replaceFile(book, 'images'),
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add a book'),
      ),
    );
  }
}

extension on AdminBookRecord {
  BookRead asBookRead() => BookRead(
    id: id,
    title: title,
    author: author,
    description: description,
    coverUrl: coverUrl,
    fileUrl: fileUrl,
    fileFormat: fileFormat,
    fileType: fileType,
    category: category,
    language: language,
    published: published,
    pageCount: pageCount,
  );
}

String _adminBookError(Object? error) {
  if (error is BackendApiException && error.statusCode >= 500) {
    return 'The books service is unavailable. Make sure the latest backend migrations have run, then refresh.';
  }
  return backendErrorMessage(
    error,
    fallback: 'We could not load the books right now. Please try again.',
  );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? colors.primaryContainer : colors.surfaceElevated,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: selected ? colors.primary : colors.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color:
                  selected ? colors.onPrimaryContainer : colors.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    required this.book,
    required this.busyMessage,
    required this.onEdit,
    required this.onPreview,
    required this.onDelete,
    required this.onReplacePdf,
    required this.onReplaceEpub,
    required this.onReplaceImages,
  });

  final AdminBookRecord book;
  final String? busyMessage;
  final VoidCallback onEdit;
  final VoidCallback onPreview;
  final VoidCallback onDelete;
  final VoidCallback onReplacePdf;
  final VoidCallback onReplaceEpub;
  final VoidCallback onReplaceImages;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final format = (book.fileFormat ?? '').toUpperCase();
    final hasFile = (book.fileUrl ?? '').isNotEmpty;
    final details =
        book.pageCount > 0
            ? '${book.pageCount} pages'
            : book.chapterCount > 0
            ? '${book.chapterCount} chapters'
            : format.isNotEmpty
            ? format
            : 'No reading file yet';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.borderSubtle),
        boxShadow: [
          BoxShadow(
            color: colors.scrim.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Cover(url: book.coverUrl),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: MizanFonts.serif,
                        color: colors.textPrimary,
                        fontSize: 17.5,
                        height: 1.22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      book.author.isEmpty ? 'Unknown author' : book.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Chip(
                          book.published ? 'Published' : 'Draft',
                          book.published ? colors.success : colors.warning,
                        ),
                        if (format.isNotEmpty) _Chip(format, colors.primary),
                        if (hasFile)
                          _Chip(details, colors.success)
                        else
                          _Chip('Needs a file', colors.error),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if ((book.description ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              book.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
          ],
          if (busyMessage != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    busyMessage!,
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busyMessage == null ? onPreview : null,
                  icon: const Icon(Icons.visibility_outlined, size: 17),
                  label: const Text('Preview'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: busyMessage == null ? onEdit : null,
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                tooltip: 'More actions',
                enabled: busyMessage == null,
                icon: Icon(
                  Icons.more_horiz_rounded,
                  color: colors.iconSecondary,
                ),
                onSelected: (value) {
                  switch (value) {
                    case 'pdf':
                      onReplacePdf();
                    case 'epub':
                      onReplaceEpub();
                    case 'images':
                      onReplaceImages();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder:
                    (_) => [
                      const PopupMenuItem(
                        value: 'pdf',
                        child: _MenuRow(
                          icon: Icons.picture_as_pdf_outlined,
                          label: 'Replace with PDF',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'epub',
                        child: _MenuRow(
                          icon: Icons.auto_stories_outlined,
                          label: 'Replace with EPUB',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'images',
                        child: _MenuRow(
                          icon: Icons.photo_library_outlined,
                          label: 'Replace with page images',
                        ),
                      ),
                      PopupMenuDivider(height: 8),
                      PopupMenuItem(
                        value: 'delete',
                        child: _MenuRow(
                          icon: Icons.delete_outline_rounded,
                          label: 'Delete book',
                          color: colors.error,
                        ),
                      ),
                    ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label, this.color});

  final IconData icon;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tone = color ?? colors.textPrimary;
    return Row(
      children: [
        Icon(icon, size: 19, color: color ?? colors.iconSecondary),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: tone, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: colors.scrim.withValues(alpha: 0.12),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 64,
          height: 92,
          color: colors.primaryContainer,
          child:
              url == null || url!.isEmpty
                  ? Icon(Icons.menu_book_rounded, color: colors.primary)
                  : MizanNetworkImage(
                    url!,
                    fit: BoxFit.cover,
                    errorBuilder:
                        (_, __, ___) => Icon(
                          Icons.menu_book_rounded,
                          color: colors.primary,
                        ),
                  ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _BookEditorSheet extends StatefulWidget {
  const _BookEditorSheet({this.book});

  final AdminBookRecord? book;

  @override
  State<_BookEditorSheet> createState() => _BookEditorSheetState();
}

class _BookEditorSheetState extends State<_BookEditorSheet> {
  late final _title = TextEditingController(text: widget.book?.title ?? '');
  late final _author = TextEditingController(text: widget.book?.author ?? '');
  late final _description = TextEditingController(
    text: widget.book?.description ?? '',
  );
  late final _category = TextEditingController(
    text: widget.book?.category ?? '',
  );
  late final _language = TextEditingController(
    text: widget.book?.language ?? 'en',
  );
  late final _sort = TextEditingController(
    text: '${widget.book?.sortOrder ?? 0}',
  );
  bool _published = false;
  String _format = 'pdf';
  PlatformFile? _bookFile;
  PlatformFile? _coverFile;
  List<PlatformFile> _pageFiles = [];
  String _status = 'Ready';
  String? _formError;
  bool _saving = false;

  String get _existingFormat {
    switch ((widget.book?.fileFormat ?? '').toLowerCase()) {
      case 'epub':
        return 'epub';
      case 'images':
        return 'images';
      case 'pdf':
        return 'pdf';
      default:
        return '';
    }
  }

  bool get _hasExistingFile =>
      (widget.book?.fileUrl ?? '').isNotEmpty ||
      (widget.book?.pageCount ?? 0) > 0;

  @override
  void initState() {
    super.initState();
    _published = widget.book?.published ?? false;
    if (_existingFormat.isNotEmpty) _format = _existingFormat;
  }

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    _description.dispose();
    _category.dispose();
    _language.dispose();
    _sort.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final result = await FilePicker.platform.pickFiles(
      withData: true,
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png'],
    );
    if (result != null) {
      setState(() {
        _coverFile = result.files.single;
        _formError = null;
      });
    }
  }

  Future<void> _pickBookFile() async {
    final result = await FilePicker.platform.pickFiles(
      withData: true,
      allowMultiple: _format == 'images',
      type: FileType.custom,
      allowedExtensions:
          _format == 'images' ? const ['jpg', 'jpeg', 'png'] : [_format],
    );
    if (result == null) return;
    setState(() {
      _formError = null;
      if (_format == 'images') {
        _pageFiles = result.files;
        _bookFile = null;
      } else {
        _bookFile = result.files.single;
        _pageFiles = [];
      }
    });
  }

  String _humanSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).round()} KB';
    return '$bytes B';
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final author = _author.text.trim();
    final category = _category.text.trim();
    if (title.isEmpty || author.isEmpty || category.isEmpty) {
      setState(() {
        _formError = 'Add a title, author, and category before saving.';
        _status = 'Details need attention';
      });
      return;
    }
    final selectedReadableFile =
        _format == 'images'
            ? _pageFiles.any((file) => file.bytes != null)
            : _bookFile?.bytes != null;
    if (widget.book == null && !selectedReadableFile) {
      setState(() {
        _formError =
            'Choose the reading file before creating the book: a PDF, EPUB, or ordered page images.';
        _status = 'Reading file required';
      });
      return;
    }
    if (widget.book != null &&
        _existingFormat.isNotEmpty &&
        _format != _existingFormat &&
        !selectedReadableFile) {
      setState(() {
        _formError =
            'Select a new ${_format.toUpperCase()} file to switch this book from ${_existingFormat.toUpperCase()}.';
        _status = 'Reading file required';
      });
      return;
    }
    if (_published && !selectedReadableFile && !_hasExistingFile) {
      setState(() {
        _formError = 'Upload the reading file before publishing this book.';
        _status = 'Reading file required';
      });
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
      _status = 'Saving book details';
    });
    try {
      final creating = widget.book == null;
      final book =
          creating
              ? await BackendApi.instance.createAdminBook(
                title: title,
                author: author,
                description:
                    _description.text.trim().isEmpty
                        ? null
                        : _description.text.trim(),
                category: category,
                language:
                    _language.text.trim().isEmpty
                        ? 'en'
                        : _language.text.trim(),
                published: false,
                sortOrder: int.tryParse(_sort.text.trim()) ?? 0,
              )
              : await BackendApi.instance.updateAdminBook(
                widget.book!.id,
                title: title,
                author: author,
                description:
                    _description.text.trim().isEmpty
                        ? null
                        : _description.text.trim(),
                category: category,
                language:
                    _language.text.trim().isEmpty
                        ? 'en'
                        : _language.text.trim(),
                published: _published,
                sortOrder: int.tryParse(_sort.text.trim()) ?? 0,
              );
      if (_coverFile?.bytes != null) {
        setState(() => _status = 'Uploading cover image');
        await BackendApi.instance.uploadAdminBookCover(
          bookId: book.id,
          bytes: _coverFile!.bytes!,
          filename: _coverFile!.name,
        );
      }
      if (_format == 'images' && _pageFiles.isNotEmpty) {
        setState(() => _status = 'Uploading ${_pageFiles.length} page images');
        final files =
            _pageFiles
                .where((file) => file.bytes != null)
                .map(
                  (file) =>
                      PickedUploadFile(filename: file.name, bytes: file.bytes!),
                )
                .toList();
        await BackendApi.instance.uploadAdminBookPages(
          bookId: book.id,
          files: files,
        );
      } else if (_bookFile?.bytes != null) {
        setState(() => _status = 'Uploading ${_format.toUpperCase()} file');
        await BackendApi.instance.uploadAdminBookFile(
          bookId: book.id,
          bytes: _bookFile!.bytes!,
          filename: _bookFile!.name,
        );
      }
      if (creating && _published) {
        setState(() => _status = 'Publishing book');
        await BackendApi.instance.updateAdminBook(book.id, published: true);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _status = 'Upload needs attention';
          _formError = backendErrorMessage(
            e,
            fallback: 'Could not save this book. Please try again.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final hasCurrentFile = _hasExistingFile;
    return DraggableScrollableSheet(
      initialChildSize: 0.94,
      minChildSize: 0.6,
      maxChildSize: 0.97,
      builder:
          (context, controller) => Container(
            decoration: BoxDecoration(
              color: colors.background,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(28),
              ),
            ),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 14, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.book == null ? 'Add a book' : 'Edit book',
                              style: TextStyle(
                                fontFamily: MizanFonts.serif,
                                color: colors.textPrimary,
                                fontSize: 25,
                                fontWeight: FontWeight.w800,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              widget.book == null
                                  ? 'Four calm steps: details, cover, file, publish.'
                                  : 'Update details or replace the reading file.',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed:
                            _saving ? null : () => Navigator.pop(context),
                        tooltip: 'Close',
                        icon: Icon(
                          Icons.close_rounded,
                          color: colors.iconSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: controller,
                    padding: EdgeInsets.fromLTRB(22, 8, 22, 26 + bottom),
                    children: [
                      if (_formError != null) ...[
                        _EditorErrorNotice(message: _formError!),
                        const SizedBox(height: 14),
                      ],
                      _EditorSection(
                        step: '1',
                        title: 'Book details',
                        hint: 'How this book appears on the shelf.',
                        child: Column(
                          children: [
                            _Field(
                              controller: _title,
                              label: 'Title',
                              icon: Icons.title_rounded,
                            ),
                            _Field(
                              controller: _author,
                              label: 'Author',
                              icon: Icons.person_outline_rounded,
                            ),
                            _Field(
                              controller: _category,
                              label: 'Category',
                              icon: Icons.category_outlined,
                            ),
                            _Field(
                              controller: _description,
                              label: 'Short description',
                              icon: Icons.notes_rounded,
                              maxLines: 3,
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: _Field(
                                    controller: _language,
                                    label: 'Language code',
                                    icon: Icons.language_rounded,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _Field(
                                    controller: _sort,
                                    label: 'Shelf order',
                                    icon: Icons.sort_rounded,
                                    keyboardType: TextInputType.number,
                                    bottomSpacing: false,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _EditorSection(
                        step: '2',
                        title: 'Cover & reading file',
                        hint:
                            'Upload the file readers will open. The cover is optional but makes the shelf feel personal.',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Reading format',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                for (final option in const [
                                  ('pdf', 'PDF', Icons.picture_as_pdf_outlined),
                                  ('epub', 'EPUB', Icons.auto_stories_outlined),
                                  (
                                    'images',
                                    'Images',
                                    Icons.photo_library_outlined,
                                  ),
                                ])
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        right: option.$1 == 'images' ? 0 : 8,
                                      ),
                                      child: _FormatOption(
                                        label: option.$2,
                                        icon: option.$3,
                                        selected: _format == option.$1,
                                        onTap:
                                            () => setState(() {
                                              _format = option.$1;
                                              _formError = null;
                                            }),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            _UploadTile(
                              icon:
                                  _format == 'images'
                                      ? Icons.photo_library_outlined
                                      : Icons.upload_file_rounded,
                              title:
                                  _format == 'images'
                                      ? _pageFiles.isEmpty
                                          ? 'Choose page images'
                                          : '${_pageFiles.length} pages ready'
                                      : _bookFile == null
                                      ? 'Choose ${_format.toUpperCase()} file'
                                      : _bookFile!.name,
                              subtitle:
                                  _format == 'images'
                                      ? _pageFiles.isEmpty
                                          ? 'Select JPG or PNG pages in reading order.'
                                          : '${_pageFiles.fold<int>(0, (sum, f) => sum + (f.size)) > 0 ? _humanSize(_pageFiles.fold<int>(0, (sum, f) => sum + f.size)) : 'Selected'} · tap to change'
                                      : _bookFile == null
                                      ? hasCurrentFile &&
                                              _format == _existingFormat
                                          ? 'A ${_format.toUpperCase()} is already uploaded. Choose a file to replace it.'
                                          : 'Tap to select from this device.'
                                      : '${_humanSize(_bookFile!.size)} · tap to change',
                              selected:
                                  _format == 'images'
                                      ? _pageFiles.isNotEmpty
                                      : _bookFile != null,
                              onTap: _pickBookFile,
                            ),
                            const SizedBox(height: 10),
                            _UploadTile(
                              icon: Icons.image_outlined,
                              title:
                                  _coverFile == null
                                      ? 'Choose cover image (optional)'
                                      : _coverFile!.name,
                              subtitle:
                                  _coverFile == null
                                      ? widget.book?.coverUrl?.isNotEmpty ==
                                              true
                                          ? 'A cover is already uploaded. Choose a new one to replace it.'
                                          : 'JPG or PNG. Portrait covers look best.'
                                      : '${_humanSize(_coverFile!.size)} · tap to change',
                              selected: _coverFile != null,
                              onTap: _pickCover,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      _EditorSection(
                        step: '3',
                        title: 'Publishing',
                        hint:
                            'Published books appear in the reader library immediately.',
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: colors.border),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _published
                                    ? Icons.public_rounded
                                    : Icons.edit_note_rounded,
                                color:
                                    _published
                                        ? colors.primary
                                        : colors.iconSecondary,
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _published
                                          ? 'Visible to readers'
                                          : 'Saved as a draft',
                                      style: TextStyle(
                                        color: colors.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _published
                                          ? 'This book is live in the library.'
                                          : 'Only admins can see it until published.',
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch.adaptive(
                                value: _published,
                                onChanged:
                                    (value) =>
                                        setState(() => _published = value),
                                activeThumbColor: colors.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (_saving) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            color: colors.primary,
                            backgroundColor: colors.surfaceContainerHigh,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _status,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: const Icon(Icons.check_rounded),
                          label: Text(
                            widget.book == null
                                ? (_published
                                    ? 'Create and publish'
                                    : 'Create book')
                                : 'Save changes',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary,
                            foregroundColor: colors.onPrimary,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
    );
  }
}

class _EditorSection extends StatelessWidget {
  const _EditorSection({
    required this.step,
    required this.title,
    required this.hint,
    required this.child,
  });

  final String step;
  final String title;
  final String hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  step,
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            hint,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _FormatOption extends StatelessWidget {
  const _FormatOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? colors.primaryContainer : colors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 21,
                color: selected ? colors.primary : colors.iconSecondary,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: TextStyle(
                  color:
                      selected
                          ? colors.onPrimaryContainer
                          : colors.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UploadTile extends StatelessWidget {
  const _UploadTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: selected ? colors.accentSoft : colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? colors.primary : colors.border,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: colors.primary),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.arrow_forward_ios_rounded,
                size: selected ? 20 : 14,
                color: colors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.icon,
    this.maxLines = 1,
    this.keyboardType,
    this.bottomSpacing = true,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final int maxLines;
  final TextInputType? keyboardType;
  final bool bottomSpacing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing ? 12 : 0),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: colors.primary, size: 20),
          filled: true,
          fillColor: colors.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}

class _EditorErrorNotice extends StatelessWidget {
  const _EditorErrorNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.error.withValues(alpha: 0.38)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline_rounded, color: colors.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: colors.textPrimary,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: colors.primary, size: 34),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: MizanFonts.serif,
                color: colors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, height: 1.45),
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.add_rounded),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
