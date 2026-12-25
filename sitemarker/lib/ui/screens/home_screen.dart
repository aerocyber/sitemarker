import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:sitemarker/core/providers/folders_provider.dart';
import 'package:sitemarker/core/providers/records_provider.dart';
import 'package:sitemarker/core/providers/settings_provider.dart';
import 'package:sitemarker/core/util/update_checker.dart';
import 'package:sitemarker/ui/components/add_options_sheet.dart';
import 'package:sitemarker/ui/components/create_record_sheet.dart';
import 'package:sitemarker/ui/components/search_bottom_sheet.dart';

// Dart Interops for android share intents
import 'package:sitemarker/core/platform/share_intent.dart';
import 'package:sitemarker/ui/components/update_dialog.dart';

class HomeScreen extends StatefulWidget {
  final StatefulNavigationShell navigationShell;

  const HomeScreen({super.key, required this.navigationShell});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int currentFolderId = 1;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();

    // Handles warm resumes when Sitemarker is already running
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _handleShareIntent();
        });
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Assuming 1 is your root folder ID
      context.read<FoldersProvider>().loadRootFolders();
      context.read<RecordsProvider>().loadRecordsByFolder(1);
      final checkEnabled = context.read<SettingsProvider>().checkUpdatesOnStart;

      if (checkEnabled) {
        UpdateChecker.check(currentVersionOverride: '3.0.0').then((result) {
          if (mounted) {
            showUpdateResultDialog(context, result, silentIfUpToDate: true);
          }
        });
      }

      // Handles cold starts launched directly from Android's share sheet
      _handleShareIntent();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  void _handleShareIntent() {
    final result = consumeAndroidShareIntent();
    if (result == null || !mounted) return;

    switch (result) {
      case SharedUrl(:final uri):
        showCreateRecordDialog(
          context,
          folderId: currentFolderId,
          initialUrl: uri.toString(),
        ).catchError((Object e, StackTrace st) {});
      case InvalidSharePayload(:final rawText):
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Invalid Share'),
            content: Text(
              'Sitemarker only accepts a single URL when sharing.\n\n'
              'Received:\n$rawText',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSettings = widget.navigationShell.currentIndex == 1;

    // Check our current route location
    final location = GoRouterState.of(context).uri;
    // If the path starts with /folder/, we are deep in the directory tree
    final canGoBack = location.path.startsWith('/folder/');

    int activeFolderId = 1; // Default to root
    if (canGoBack && location.pathSegments.length == 2) {
      activeFolderId = int.tryParse(location.pathSegments[1]) ?? 1;
    }

    if (activeFolderId != currentFolderId) {
      currentFolderId = activeFolderId;

      // WidgetsBinding.instance.addPostFrameCallback((_) {
      //   if (mounted) {
      //     context.read<RecordsProvider>().loadRecordsByFolder(activeFolderId);
      //   }
      // });
    }

    return SafeArea(
      child: Scaffold(
        extendBody: true,
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight + 16.0),
          child: Padding(
            padding: const EdgeInsets.only(right: 30, left: 30, top: 16),
            child: AppBar(
              leadingWidth: 75,

              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(30),
              ),
              // elevation: 5,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHigh,
              actionsPadding: EdgeInsets.all(10),

              centerTitle: true,
              scrolledUnderElevation: 3.0,
              surfaceTintColor: Colors.transparent,
              shadowColor: Theme.of(context).shadowColor.withValues(alpha: 0.4),

              // Dynamically swap the leading icon!
              leading: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: canGoBack
                    ? IconButton(
                        key: const ValueKey('nav_back'),
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () =>
                            context.pop(), // Pop the nested folder route
                      )
                    : IconButton(
                        key: const ValueKey('nav_profile'),
                        icon: const Icon(Icons.account_circle_outlined),
                        onPressed: () => context.push('/profile'),
                      ),
              ),

              title: const Text(
                'Sitemarker',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              actions: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: isSettings
                      ? const SizedBox.shrink(key: ValueKey('add_hidden'))
                      : IconButton(
                          key: const ValueKey('add_visible'),
                          icon: const Icon(Icons.add),
                          onPressed: () => showAddOptionsDialog(
                            context,
                            currentFolderId: activeFolderId,
                          ),
                        ),
                ),
                const SizedBox(width: 15),
              ],
            ),
          ),
        ),

        body: widget.navigationShell,

        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: AnimatedScale(
          scale: isSettings ? 0.0 : 1.0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOutCubic,
          child: FloatingActionButton(
            shape: const CircleBorder(),
            onPressed: () => showSearchBottomSheet(context),
            elevation: 2,
            child: const Icon(Icons.search),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            // Using the 32.0 padding that you preferred
            padding: const EdgeInsets.only(
              left: 32.0,
              right: 32.0,
              bottom: 16.0,
            ),
            child: BottomAppBar(
              padding: EdgeInsets.zero,
              // We pass ONLY the host shape (the pill) and omit the guest (the cutout).
              // This gives you a flawless pill shape, and the FAB will hover elegantly over it!
              shape: const AutomaticNotchedShape(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(32.0)),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: NavigationBar(
                // You can control the height here so the pill isn't too thick
                height: 60,
                selectedIndex: widget.navigationShell.currentIndex,
                onDestinationSelected: (index) =>
                    widget.navigationShell.goBranch(
                      index,
                      initialLocation:
                          index == widget.navigationShell.currentIndex,
                    ),
                elevation: 0,
                backgroundColor: Colors.transparent,

                labelBehavior:
                    NavigationDestinationLabelBehavior.onlyShowSelected,

                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.bookmarks_outlined),
                    selectedIcon: Icon(Icons.bookmarks),
                    label:
                        'Records', // Still required by the widget, even if hidden
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: 'Settings',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
