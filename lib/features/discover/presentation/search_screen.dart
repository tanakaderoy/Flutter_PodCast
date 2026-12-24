import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:pod_cast_app/features/discover/presentation/open_podcast.dart';
import 'package:pod_cast_app/ui/components/account_action.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';

/// Podcast search (#2): pill search bar + debounced iTunes results.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final _text = TextEditingController(text: widget.initialQuery ?? '');
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    final q = widget.initialQuery;
    if (q != null && q.trim().isNotEmpty) {
      Future.microtask(() {
        if (mounted) {
          unawaited(ref.read(searchControllerProvider.notifier).submit(q));
        }
      });
    }
  }

  @override
  void didUpdateWidget(SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery) {
      final q = widget.initialQuery ?? '';
      _text.value = TextEditingValue(
        text: q,
        selection: TextSelection.collapsed(offset: q.length),
      );
      Future.microtask(() {
        if (mounted) {
          unawaited(ref.read(searchControllerProvider.notifier).submit(q));
        }
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tabReselectProvider, (_, next) {
      if (next.$1 == 1 && _scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: context.motion(Durations.medium4),
          curve: Easing.emphasizedDecelerate,
        );
      }
    });
    final search = ref.watch(searchControllerProvider);
    final controller = ref.read(searchControllerProvider.notifier);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.lg,
                Space.sm,
              ),
              child: SearchBar(
                controller: _text,
                hintText: context.l10n.searchHint,
                leading: const Icon(Icons.search_rounded),
                textInputAction: TextInputAction.search,
                onChanged: (v) {
                  setState(() {});
                  controller.onQueryChanged(v);
                },
                onSubmitted: controller.submit,
                trailing: [
                  if (_text.text.isNotEmpty)
                    IconButton(
                      tooltip: context.l10n.commonClear,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _text.clear();
                        setState(() {});
                        controller.onQueryChanged('');
                      },
                    )
                  else
                    AccountAction(
                      onPressed: () => context.push(Routes.settings),
                    ),
                ],
              ),
            ),
            Expanded(
              child: search.term.isEmpty
                  ? EmptyState(
                      icon: Icons.search_rounded,
                      title: context.l10n.searchPromptTitle,
                      message: context.l10n.searchPromptMessage,
                    )
                  : AsyncValueView(
                      value: search.results,
                      onRetry: () => controller.submit(search.term),
                      data: (results) => results.isEmpty
                          ? Semantics(
                              liveRegion: true,
                              child: EmptyState(
                                icon: Icons.search_off_rounded,
                                title: context.l10n.searchNoResultsTitle,
                                message: context.l10n.searchNoResultsMessage(
                                  search.term,
                                ),
                              ),
                            )
                          : Column(
                              children: [
                                Semantics(
                                  liveRegion: true,
                                  label: context.l10n.searchResultsCount(
                                    results.length,
                                  ),
                                  child: const SizedBox.shrink(),
                                ),
                                Expanded(
                                  child: ListView.builder(
                                    controller: _scroll,
                                    itemCount: results.length,
                                    itemBuilder: (context, i) {
                                      final r = results[i];
                                      return ListTile(
                                        leading: ArtworkImage(
                                          url: r.artworkUrl,
                                          size: Sizes.artRow,
                                        ),
                                        title: Text(
                                          r.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: Text(
                                          [r.author, ?r.genre].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context.text.bodyMedium
                                              ?.copyWith(
                                                color: context
                                                    .colors
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                        onTap: () =>
                                            openSearchResult(context, r),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
