import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mizan_fonts.dart';
import '../../core/theme/theme_extensions.dart';
import '../../services/backend_api.dart';
import '../../services/book_offline_store.dart';
import '../../widgets/mizan_async_state.dart';
import '../../widgets/mizan_network_image.dart';
import 'book_reader_screen.dart';

/// A quiet home shelf: covers you can browse at a glance, with the title,
/// author and reading weight kept close so choosing a book feels unhurried.
class BooksListScreen extends ConsumerStatefulWidget {
  const BooksListScreen({super.key});

  @override
  ConsumerState<BooksListScreen> createState() => _BooksListScreenState();
}

class _BooksListScreenState extends ConsumerState<BooksListScreen> {
  late Future<List<BookRead>> _future;
  final _searchController = TextEditingController();
  String _category = 'All';

  @override
  void initState() {
    super.initState();
    _future = _loadBooks();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<List<BookRead>> _loadBooks() async {
    try {
      final books = await BackendApi.instance.getBooks();
      await BookOfflineStore.instance.saveCatalog(books);
      return books;
    } catch (_) {
      final cached = await BookOfflineStore.instance.loadCatalog();
      if (cached != null) return cached;
      rethrow;
    }
  }

  void _refresh() {
    setState(() {
      _future = _loadBooks();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.arrow_back_rounded, color: colors.iconPrimary),
        ),
        title: Text(
          'Library',
          style: TextStyle(
            color: colors.textPrimary,
            fontFamily: MizanFonts.serif,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: Icon(Icons.refresh_rounded, color: colors.iconPrimary),
            tooltip: 'Refresh library',
          ),
        ],
      ),
      body: FutureBuilder<List<BookRead>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const MizanSkeletonList(
              itemCount: 4,
              itemHeight: 108,
              label: 'Loading your library',
            );
          }
          if (snapshot.hasError) {
            return MizanErrorState(
              title: 'Could not load books',
              message: 'Your library could not be loaded. Please try again.',
              onRetry: _refresh,
            );
          }
          final books = snapshot.data ?? [];
          if (books.isEmpty) {
            return const MizanEmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No books available yet',
              message: 'New books will appear here when they are published.',
              prompt: 'Your shelf is being prepared.',
            );
          }
          return _ShelfBody(
            books: books,
            searchController: _searchController,
            category: _category,
            onSearchChanged: (_) => setState(() {}),
            onCategoryChanged: (value) => setState(() => _category = value),
            onRefresh: _refresh,
          );
        },
      ),
    );
  }
}

class _ShelfBody extends StatelessWidget {
  const _ShelfBody({
    required this.books,
    required this.searchController,
    required this.category,
    required this.onSearchChanged,
    required this.onCategoryChanged,
    required this.onRefresh,
  });

  final List<BookRead> books;
  final TextEditingController searchController;
  final String category;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onCategoryChanged;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final categories =
        <String>{
            for (final book in books)
              if (book.category.trim().isNotEmpty) book.category.trim(),
          }.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final query = searchController.text.trim().toLowerCase();
    final visible =
        books.where((book) {
          final matchesCategory =
              category == 'All' || book.category.trim() == category;
          final haystack =
              '${book.title} ${book.author} ${book.category} ${book.description ?? ''}'
                  .toLowerCase();
          return matchesCategory && (query.isEmpty || haystack.contains(query));
        }).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        final horizontal = wide ? 28.0 : 20.0;
        final columns =
            constraints.maxWidth >= 1040
                ? 4
                : constraints.maxWidth >= 720
                ? 3
                : 2;
        return RefreshIndicator(
          onRefresh: () async => onRefresh(),
          color: colors.primary,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 40),
            children: [
              Text(
                'A shelf for quiet reading',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontFamily: MizanFonts.serif,
                  fontSize: 27,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${books.length} book${books.length == 1 ? '' : 's'} chosen for reflection and practice.',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: searchController,
                onChanged: onSearchChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search the shelf',
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: colors.iconSecondary,
                  ),
                  suffixIcon:
                      searchController.text.isEmpty
                          ? null
                          : IconButton(
                            tooltip: 'Clear search',
                            icon: Icon(
                              Icons.close_rounded,
                              color: colors.iconSecondary,
                            ),
                            onPressed: () {
                              searchController.clear();
                              onSearchChanged('');
                            },
                          ),
                  filled: true,
                  fillColor: colors.surfaceElevated,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: colors.borderSubtle),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: colors.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(color: colors.primary, width: 1.4),
                  ),
                ),
              ),
              if (categories.isNotEmpty) ...[
                const SizedBox(height: 14),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final item in ['All', ...categories])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _CategoryChip(
                            label: item,
                            selected: category == item,
                            onTap: () => onCategoryChanged(item),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),
              if (visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 48),
                  child: Column(
                    children: [
                      Icon(
                        Icons.search_off_rounded,
                        size: 40,
                        color: colors.iconSecondary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No books match that search',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontFamily: MizanFonts.serif,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Try another word or return to the whole shelf.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: wide ? 22 : 16,
                    mainAxisSpacing: wide ? 24 : 20,
                    mainAxisExtent: wide ? 300 : 262,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final book = visible[index];
                    return _ShelfBookTile(
                      book: book,
                      onTap:
                          () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => BookReaderScreen(book: book),
                            ),
                          ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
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
          duration: const Duration(milliseconds: 150),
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

class _ShelfBookTile extends StatelessWidget {
  const _ShelfBookTile({required this.book, required this.onTap});

  final BookRead book;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final format = (book.fileFormat ?? '').toUpperCase();
    final meta =
        book.pageCount > 0
            ? '${book.pageCount} pages'
            : (book.chapterCount ?? 0) > 0
            ? '${book.chapterCount} chapters'
            : format.isNotEmpty
            ? format
            : 'Preparing';
    return Semantics(
      button: true,
      label: '${book.title} by ${book.author}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [
                      BoxShadow(
                        color: colors.scrim.withValues(alpha: 0.18),
                        blurRadius: 14,
                        offset: const Offset(0, 7),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: _BookCover(book: book),
                  ),
                ),
              ),
              const SizedBox(height: 11),
              Text(
                book.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontFamily: MizanFonts.serif,
                  fontSize: 15.5,
                  height: 1.22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                book.author.isEmpty ? 'Unknown author' : book.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if ((book.totalReadingTime ?? 0) > 0)
                    Text(
                      '${book.totalReadingTime} min',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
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

/// Covers carry the shelf, so a book without uploaded artwork still gets a
/// cloth-bound, typographic cover rather than a grey placeholder.
class _BookCover extends StatelessWidget {
  const _BookCover({required this.book});

  final BookRead book;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final url = book.coverUrl?.trim() ?? '';
    if (url.isNotEmpty) {
      return MizanNetworkImage(
        url,
        fit: BoxFit.cover,
        placeholderColor: colors.primaryContainer,
        errorBuilder: (_, __, ___) => _TypographicCover(book: book),
      );
    }
    return _TypographicCover(book: book);
  }
}

class _TypographicCover extends StatelessWidget {
  const _TypographicCover({required this.book});

  final BookRead book;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            dark ? colors.primaryContainer : const Color(0xFFF3E7D7),
            dark ? colors.surfaceContainerHigh : const Color(0xFFE6D4BC),
          ],
        ),
        border: Border.all(
          color: colors.primary.withValues(alpha: 0.22),
          width: 1,
        ),
      ),
      child: Stack(
        children: [
          // The cloth spine on the left edge.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colors.primary.withValues(alpha: 0.32),
                    colors.primary.withValues(alpha: 0.10),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 14, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 2,
                  color: colors.primary.withValues(alpha: 0.55),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: Text(
                    book.title,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontFamily: MizanFonts.serif,
                      fontSize: 17,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  book.author.isEmpty ? '' : book.author,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 11,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 12,
                      color: colors.primary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        book.category.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.primary.withValues(alpha: 0.85),
                          fontSize: 8.5,
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
