import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:epub_view/epub_view.dart' hide Image;
import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

import '../../core/theme/design_tokens.dart';
import '../../core/theme/mizan_fonts.dart';
import '../../core/theme/theme_extensions.dart';
import '../../services/backend_api.dart';
import '../../services/book_offline_store.dart';

/// Reader chrome that treats every format as a book: warm paper, quiet
/// controls, a visible sense of place, and serif text that is comfortable to
/// stay with.
class BookReaderScreen extends StatefulWidget {
  const BookReaderScreen({
    super.key,
    required this.book,
    this.adminPreview = false,
  });

  final BookRead book;
  final bool adminPreview;

  @override
  State<BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<BookReaderScreen> {
  late Future<BookDetail> _future;
  EpubController? _epubController;
  int _page = 0;
  bool _bookmarked = false;
  bool _bookmarkBusy = false;
  bool _offlineBusy = false;

  @override
  void initState() {
    super.initState();
    _future = _loadBook();
    if (!widget.adminPreview) _loadBookmark();
  }

  Future<BookDetail> _loadBook() async {
    if (!widget.adminPreview) {
      final cached = await BookOfflineStore.instance.loadDetail(widget.book.id);
      if (cached != null) return cached;
    }
    final book =
        widget.adminPreview
            ? await BackendApi.instance.getAdminBook(widget.book.id)
            : await BackendApi.instance.getBook(widget.book.id);
    if (!widget.adminPreview) {
      await BookOfflineStore.instance.saveDetail(book);
    }
    return book;
  }

  void _retryLoad() {
    setState(() {
      _future = _loadBook();
    });
  }

  Future<void> _saveForOffline() async {
    if (_offlineBusy || widget.adminPreview) return;
    setState(() => _offlineBusy = true);
    try {
      final book = await _future;
      await BookOfflineStore.instance.saveDetail(book);
      final format = (book.fileFormat ?? '').toLowerCase();
      if (book.fileUrl != null && (format == 'pdf' || format == 'epub')) {
        await BookOfflineStore.instance.downloadContent(
          bookId: book.id,
          url: BackendApi.instance.absoluteApiUrl(book.fileUrl!),
          format: format,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            format == 'images'
                ? 'Book saved. Pages become available offline as you read them.'
                : 'This book is available offline.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            backendErrorMessage(
              error,
              fallback: 'Could not save this book for offline reading.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _offlineBusy = false);
    }
  }

  Future<void> _loadBookmark() async {
    try {
      final rows = await BackendApi.instance.getBookmarks();
      if (!mounted) return;
      setState(
        () =>
            _bookmarked = rows.any(
              (row) => (row['book_id'] as num?)?.toInt() == widget.book.id,
            ),
      );
    } catch (_) {}
  }

  Future<void> _toggleBookmark() async {
    if (_bookmarkBusy || widget.adminPreview) return;
    final previous = _bookmarked;
    setState(() {
      _bookmarkBusy = true;
      _bookmarked = !previous;
    });
    try {
      if (_bookmarked) {
        await BackendApi.instance.bookmarkBook(bookId: widget.book.id);
      } else {
        await BackendApi.instance.unbookmarkBook(bookId: widget.book.id);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _bookmarked ? 'Book saved to your bookmarks' : 'Bookmark removed',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _bookmarked = previous);
    } finally {
      if (mounted) setState(() => _bookmarkBusy = false);
    }
  }

  @override
  void dispose() {
    _epubController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final author = widget.book.author.trim();
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 4,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontFamily: MizanFonts.serif,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (author.isNotEmpty)
              Text(
                author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        actions: [
          if (!widget.adminPreview)
            IconButton(
              onPressed: _bookmarkBusy ? null : _toggleBookmark,
              tooltip: _bookmarked ? 'Remove bookmark' : 'Save bookmark',
              icon: Icon(
                _bookmarked
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                color: _bookmarked ? colors.primary : colors.iconPrimary,
              ),
            ),
          if (!widget.adminPreview)
            IconButton(
              onPressed: _offlineBusy ? null : _saveForOffline,
              tooltip: 'Save for offline',
              icon:
                  _offlineBusy
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : Icon(
                        Icons.download_for_offline_outlined,
                        color: colors.iconPrimary,
                      ),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<BookDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _ReaderLoading(
              title: widget.book.title,
              body: 'Opening your book on warm paper...',
            );
          }
          if (snapshot.hasError || snapshot.data == null) {
            return _ReaderState(
              icon: Icons.menu_book_outlined,
              title: 'This book is not available',
              body:
                  'It may have been unpublished or removed. Check your connection and try again.',
              actionLabel: 'Try again',
              onAction: _retryLoad,
            );
          }
          final book = snapshot.data!;
          final format =
              (book.fileFormat ?? widget.book.fileFormat ?? '').toLowerCase();
          if (format == 'pdf' && (book.fileUrl ?? '').isNotEmpty) {
            unawaited(
              BackendApi.instance
                  .saveReadingProgress(bookId: book.id, chapterNumber: 1)
                  .catchError((_) {}),
            );
            return _PdfBook(
              bookId: book.id,
              url: BackendApi.instance.absoluteApiUrl(book.fileUrl!),
              title: book.title,
            );
          }
          if (format == 'epub' && (book.fileUrl ?? '').isNotEmpty) {
            return _EpubBook(
              bookId: book.id,
              url: BackendApi.instance.absoluteApiUrl(book.fileUrl!),
              title: book.title,
              controllerBuilder: _setEpubController,
            );
          }
          if (format == 'images' || book.pages.isNotEmpty) {
            return _ImageBook(
              pages: book.pages,
              index: _page,
              onChanged: (value) => setState(() => _page = value),
            );
          }
          if (book.chapters.isNotEmpty) {
            return _ChapterBook(chapters: book.chapters, bookId: book.id);
          }
          return const _ReaderState(
            icon: Icons.hourglass_empty_rounded,
            title: 'Reading content is not ready yet',
            body: 'Please check back after this book has finished processing.',
          );
        },
      ),
    );
  }

  EpubController _setEpubController(Uint8List bytes) {
    _epubController?.dispose();
    _epubController = EpubController(document: EpubDocument.openData(bytes));
    return _epubController!;
  }
}

/// Shared first-open state used by PDF, EPUB and image downloads.
class _ReaderLoading extends StatelessWidget {
  const _ReaderLoading({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.auto_stories_rounded,
                  color: colors.primary,
                  size: 34,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontFamily: MizanFonts.serif,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: 120,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    color: colors.primary,
                    backgroundColor: colors.surfaceContainerHigh,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PdfBook extends StatefulWidget {
  const _PdfBook({
    required this.bookId,
    required this.url,
    required this.title,
  });

  final int bookId;
  final String url;
  final String title;

  @override
  State<_PdfBook> createState() => _PdfBookState();
}

class _PdfBookState extends State<_PdfBook> {
  late Future<File> _future;
  final PdfViewerController _controller = PdfViewerController();
  int _currentPage = 1;
  int _pageCount = 0;

  @override
  void initState() {
    super.initState();
    _future = BookOfflineStore.instance.downloadContent(
      bookId: widget.bookId,
      url: widget.url,
      format: 'pdf',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FutureBuilder<File>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _ReaderLoading(
            title: widget.title,
            body: 'Saving the PDF on this device so pages turn smoothly.',
          );
        }
        if (snapshot.hasError || snapshot.data == null) {
          return _ReaderState(
            icon: Icons.error_outline_rounded,
            title: 'Could not open this PDF',
            body: 'Connect to the internet and try again.',
            actionLabel: 'Try again',
            onAction: () {
              setState(() {
                _future = BookOfflineStore.instance.downloadContent(
                  bookId: widget.bookId,
                  url: widget.url,
                  format: 'pdf',
                );
              });
            },
          );
        }
        return Stack(
          children: [
            SfPdfViewer.file(
              snapshot.data!,
              controller: _controller,
              canShowScrollHead: false,
              canShowScrollStatus: false,
              pageLayoutMode: PdfPageLayoutMode.continuous,
              scrollDirection: PdfScrollDirection.vertical,
              onDocumentLoaded: (details) {
                if (!mounted) return;
                setState(() => _pageCount = details.document.pages.count);
              },
              onPageChanged: (details) {
                if (!mounted) return;
                setState(() => _currentPage = details.newPageNumber);
              },
            ),
            if (_pageCount > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 14,
                child: Center(
                  child: _PagePill(
                    label: 'Page $_currentPage of $_pageCount',
                    background: colors.surfaceElevated.withValues(alpha: 0.94),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _EpubBook extends StatefulWidget {
  const _EpubBook({
    required this.bookId,
    required this.url,
    required this.title,
    required this.controllerBuilder,
  });

  final int bookId;
  final String url;
  final String title;
  final EpubController Function(Uint8List bytes) controllerBuilder;

  @override
  State<_EpubBook> createState() => _EpubBookState();
}

class _EpubBookState extends State<_EpubBook> {
  late Future<EpubController> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<EpubController> _load() async {
    final file = await BookOfflineStore.instance.downloadContent(
      bookId: widget.bookId,
      url: widget.url,
      format: 'epub',
    );
    return widget.controllerBuilder(await file.readAsBytes());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FutureBuilder<EpubController>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _ReaderLoading(
            title: widget.title,
            body: 'Saving the EPUB and laying out its pages...',
          );
        }
        if (snapshot.hasError || snapshot.data == null) {
          return _ReaderState(
            icon: Icons.error_outline_rounded,
            title: 'Could not open EPUB',
            body: 'Connect to the internet and try again.',
            actionLabel: 'Try again',
            onAction: () {
              setState(() {
                _future = _load();
              });
            },
          );
        }
        return ColoredBox(
          color: colors.surfaceElevated,
          child: EpubView(
            controller: snapshot.data!,
            builders: EpubViewBuilders<DefaultBuilderOptions>(
              options: DefaultBuilderOptions(
                textStyle: TextStyle(
                  color: colors.textPrimary,
                  fontFamily: MizanFonts.serif,
                  fontSize: 17.5,
                  height: 1.75,
                ),
                chapterPadding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
                paragraphPadding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              loaderBuilder:
                  (_) => _ReaderLoading(
                    title: widget.title,
                    body: 'Opening your chapter...',
                  ),
            ),
          ),
        );
      },
    );
  }
}

class _ImageBook extends StatefulWidget {
  const _ImageBook({
    required this.pages,
    required this.index,
    required this.onChanged,
  });

  final List<BookPageRead> pages;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<_ImageBook> createState() => _ImageBookState();
}

class _ImageBookState extends State<_ImageBook> {
  late int _index = widget.index.clamp(
    0,
    widget.pages.isEmpty ? 0 : widget.pages.length - 1,
  );
  late final PageController _pageController = PageController(
    initialPage: _index,
  );

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int value) {
    if (widget.pages.isEmpty) return;
    final next = value.clamp(0, widget.pages.length - 1);
    if (next == _index) return;
    setState(() => _index = next);
    widget.onChanged(next);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pages = widget.pages;
    if (pages.isEmpty) {
      return const _ReaderState(
        icon: Icons.image_not_supported_outlined,
        title: 'No pages uploaded',
        body: 'This image-based book has no readable pages yet.',
      );
    }
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: pages.length,
            onPageChanged: (value) {
              if (value == _index) return;
              setState(() => _index = value);
              widget.onChanged(value);
            },
            itemBuilder: (context, pageIndex) {
              final page = pages[pageIndex];
              return Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Center(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: colors.scrim.withValues(alpha: 0.16),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InteractiveViewer(
                      minScale: 1,
                      maxScale: 4,
                      child: _CachedBookPage(page: page),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: BoxDecoration(
              color: colors.background,
              border: Border(top: BorderSide(color: colors.borderSubtle)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: _index > 0 ? () => _goTo(_index - 1) : null,
                      tooltip: 'Previous page',
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        'Page ${_index + 1} of ${pages.length}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontFamily: MizanFonts.serif,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed:
                          _index < pages.length - 1
                              ? () => _goTo(_index + 1)
                              : null,
                      tooltip: 'Next page',
                      icon: const Icon(Icons.arrow_forward_rounded),
                    ),
                  ],
                ),
                if (pages.length > 1)
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                      activeTrackColor: colors.primary,
                      inactiveTrackColor: colors.surfaceContainerHigh,
                      thumbColor: colors.primary,
                    ),
                    child: Slider(
                      value: _index.toDouble(),
                      min: 0,
                      max: (pages.length - 1).toDouble(),
                      divisions: pages.length - 1,
                      onChanged: (value) => _goTo(value.round()),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CachedBookPage extends StatefulWidget {
  const _CachedBookPage({required this.page});

  final BookPageRead page;

  @override
  State<_CachedBookPage> createState() => _CachedBookPageState();
}

class _CachedBookPageState extends State<_CachedBookPage> {
  late Future<File> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<File> _load() async {
    final cached = await BookOfflineStore.instance.existingPage(widget.page);
    if (cached != null) return cached;
    final url = BackendApi.instance.absoluteApiUrl(widget.page.imageUrl);
    return BookOfflineStore.instance.cachePage(page: widget.page, url: url);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FutureBuilder<File>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(36),
              child: CircularProgressIndicator(color: colors.primary),
            ),
          );
        }
        if (snapshot.hasError || snapshot.data == null) {
          return _ReaderState(
            icon: Icons.broken_image_outlined,
            title: 'Page image unavailable',
            body:
                'Connect to the internet to save this page for offline reading.',
            actionLabel: 'Try again',
            onAction: () => setState(() => _future = _load()),
          );
        }
        return Image.file(snapshot.data!, fit: BoxFit.contain);
      },
    );
  }
}

class _ChapterBook extends StatefulWidget {
  const _ChapterBook({required this.chapters, required this.bookId});

  final List<BookChapterRead> chapters;
  final int bookId;

  @override
  State<_ChapterBook> createState() => _ChapterBookState();
}

class _ChapterBookState extends State<_ChapterBook> {
  int _selectedIndex = 0;
  double _fontSize = 19;
  bool _restoringPosition = true;

  @override
  void initState() {
    super.initState();
    _restorePosition();
  }

  Future<void> _restorePosition() async {
    try {
      final progress = await BackendApi.instance.getLastReadingProgress();
      if (!mounted) return;
      final progressBook = (progress?['book_id'] as num?)?.toInt();
      final chapterNumber = (progress?['chapter_number'] as num?)?.toInt();
      final index = widget.chapters.indexWhere(
        (chapter) => chapter.chapterNumber == chapterNumber,
      );
      if (progressBook == widget.bookId && index >= 0) {
        setState(() => _selectedIndex = index);
      }
    } catch (_) {
      // A missing progress record simply opens at the first chapter.
    } finally {
      if (mounted) setState(() => _restoringPosition = false);
    }
  }

  void _persistProgress() {
    final chapter = widget.chapters[_selectedIndex];
    unawaited(
      BackendApi.instance
          .saveReadingProgress(
            bookId: widget.bookId,
            chapterNumber: chapter.chapterNumber,
          )
          .catchError((_) {}),
    );
  }

  void _goToChapter(int index) {
    if (index < 0 ||
        index >= widget.chapters.length ||
        index == _selectedIndex) {
      return;
    }
    setState(() => _selectedIndex = index);
    _persistProgress();
  }

  void _changeFontSize(double delta) {
    setState(() => _fontSize = (_fontSize + delta).clamp(16.0, 25.0));
  }

  Future<void> _openContents() async {
    final selected = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        final colors = sheetContext.colors;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 2, 22, 12),
                child: Text(
                  'Contents',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontFamily: MizanFonts.serif,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: widget.chapters.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final chapter = widget.chapters[index];
                    final current = index == _selectedIndex;
                    return Material(
                      color:
                          current
                              ? colors.primaryContainer
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => Navigator.pop(sheetContext, index),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 28,
                                child: Text(
                                  '${chapter.chapterNumber}',
                                  style: TextStyle(
                                    color: colors.primary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  chapter.title.trim().isEmpty
                                      ? 'Chapter ${chapter.chapterNumber}'
                                      : chapter.title,
                                  style: TextStyle(
                                    color:
                                        current
                                            ? colors.onPrimaryContainer
                                            : colors.textPrimary,
                                    fontFamily: MizanFonts.serif,
                                    fontSize: 15.5,
                                    height: 1.3,
                                    fontWeight:
                                        current
                                            ? FontWeight.w800
                                            : FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (current)
                                Icon(
                                  Icons.menu_book_rounded,
                                  size: 17,
                                  color: colors.primary,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
    if (selected != null && mounted) _goToChapter(selected);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final chapter = widget.chapters[_selectedIndex];
    final isFirst = _selectedIndex == 0;
    final isLast = _selectedIndex == widget.chapters.length - 1;
    final progress =
        (widget.chapters.length <= 1)
            ? 1.0
            : (_selectedIndex + 1) / widget.chapters.length;
    final content = (chapter.content ?? '').trim();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 14, 2),
          child: Row(
            children: [
              Icon(
                Icons.menu_book_rounded,
                size: 15,
                color: colors.primary.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'READING',
                  style: TextStyle(
                    color: colors.primary,
                    fontSize: 10.5,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Smaller text',
                visualDensity: VisualDensity.compact,
                onPressed: _fontSize <= 16 ? null : () => _changeFontSize(-1),
                icon: Icon(
                  Icons.text_decrease_rounded,
                  size: 20,
                  color: colors.iconSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Larger text',
                visualDensity: VisualDensity.compact,
                onPressed: _fontSize >= 25 ? null : () => _changeFontSize(1),
                icon: Icon(
                  Icons.text_increase_rounded,
                  size: 20,
                  color: colors.iconSecondary,
                ),
              ),
              IconButton(
                tooltip: 'Chapter contents',
                visualDensity: VisualDensity.compact,
                onPressed: _openContents,
                icon: Icon(
                  Icons.format_list_bulleted_rounded,
                  size: 20,
                  color: colors.iconSecondary,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: ValueKey('chapter-${chapter.id}'),
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(24, 26, 24, 34),
                  decoration: BoxDecoration(
                    color: colors.surfaceElevated,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: colors.borderSubtle),
                    boxShadow: [
                      BoxShadow(
                        color: colors.scrim.withValues(alpha: 0.06),
                        blurRadius: 22,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'CHAPTER ${chapter.chapterNumber}',
                              style: TextStyle(
                                color: colors.onPrimaryContainer,
                                fontSize: 10,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (_restoringPosition)
                            SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: colors.primary.withValues(alpha: 0.6),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        chapter.title.trim().isEmpty
                            ? 'Chapter ${chapter.chapterNumber}'
                            : chapter.title,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontFamily: MizanFonts.serif,
                          fontSize: 28,
                          height: 1.25,
                          letterSpacing: 0.1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Expanded(
                            child: Divider(
                              color: colors.borderSubtle,
                              height: 1,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Icon(
                              Icons.auto_stories_outlined,
                              size: 15,
                              color: colors.primary.withValues(alpha: 0.7),
                            ),
                          ),
                          Expanded(
                            child: Divider(
                              color: colors.borderSubtle,
                              height: 1,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      if (content.isEmpty)
                        Text(
                          'This chapter is waiting for its text.',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontFamily: MizanFonts.serif,
                            fontStyle: FontStyle.italic,
                            fontSize: 17,
                            height: 1.7,
                          ),
                        )
                      else
                        SelectableText(
                          content,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontFamily: MizanFonts.serif,
                            fontSize: _fontSize,
                            height: 1.85,
                            letterSpacing: 0.1,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
            decoration: BoxDecoration(
              color: colors.background,
              border: Border(top: BorderSide(color: colors.borderSubtle)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'Chapter ${_selectedIndex + 1} of ${widget.chapters.length}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          minHeight: 4,
                          value: progress,
                          color: colors.primary,
                          backgroundColor: colors.surfaceContainerHigh,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${(progress * 100).round()}%',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            isFirst
                                ? null
                                : () => _goToChapter(_selectedIndex - 1),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Previous'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed:
                            isLast
                                ? null
                                : () => _goToChapter(_selectedIndex + 1),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: const Text('Next'),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primary,
                          foregroundColor: colors.onPrimary,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PagePill extends StatelessWidget {
  const _PagePill({required this.label, required this.background});

  final String label;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ReaderState extends StatelessWidget {
  const _ReaderState({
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(MizanSpacing.xxxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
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
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontFamily: MizanFonts.serif,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textSecondary,
                  height: 1.45,
                  fontSize: 13.5,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: onAction,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(actionLabel!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
