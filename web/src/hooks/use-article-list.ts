import { useMemo } from 'react'
import { useAppStore } from '@/store/app-store'
import { useArticles, useArticlesGrouped, useSearch, useStoryGroups } from '@/hooks/use-queries'
import { buildSections, storyIndex, visibleArticles } from '@/lib/article-list'

/**
 * The article list as shown: the same queries, sort, grouping, search and
 * story threads for the list itself, the j/k keys and Next Unread.
 */
export function useArticleList() {
  const selectedFilter = useAppStore((s) => s.selectedFilter)
  const sortBy = useAppStore((s) => s.sortBy)
  const groupBy = useAppStore((s) => s.groupBy)
  const hideDuplicates = useAppStore((s) => s.hideDuplicates)
  const groupByStory = useAppStore((s) => s.groupByStory)
  const expandedStories = useAppStore((s) => s.expandedStories)
  const isSearching = useAppStore((s) => s.isSearching)
  const searchQuery = useAppStore((s) => s.searchQuery)
  const searchIncludeSummaries = useAppStore((s) => s.searchIncludeSummaries)

  const flat = useArticles(selectedFilter, sortBy, hideDuplicates)
  const grouped = useArticlesGrouped(groupBy)
  const search = useSearch(isSearching ? searchQuery : '', searchIncludeSummaries)
  const { data: storyGroups } = useStoryGroups()

  const isGrouped = groupBy !== 'none' && !isSearching

  const storyOf = useMemo(() => storyIndex(storyGroups ?? []), [storyGroups])

  const sections = useMemo(
    () =>
      buildSections({
        isSearching,
        searchResults: search.data ?? [],
        grouped: isGrouped,
        serverGroups: grouped.data?.groups ?? [],
        articles: flat.data?.pages.flat() ?? [],
        topicArticleIds:
          typeof selectedFilter === 'object' && selectedFilter.type === 'topic'
            ? new Set(selectedFilter.articleIds)
            : null,
        groupByStory,
        storyOf,
        expandedStories: new Set(expandedStories),
      }),
    [isSearching, search.data, isGrouped, grouped.data, flat.data, selectedFilter, groupByStory, storyOf, expandedStories]
  )

  const articles = useMemo(() => visibleArticles(sections), [sections])

  return {
    sections,
    /** Every article with a row on screen, top to bottom. */
    articles,
    storyGroups: storyGroups ?? [],
    isGrouped,
    isLoading: (isGrouped ? grouped.isLoading : flat.isLoading) || search.isLoading,
    isTopicClustering: groupBy === 'topic' && grouped.isLoading && !isSearching,
    canLoadMore: !!flat.hasNextPage && !isSearching && !isGrouped,
    isLoadingMore: flat.isFetchingNextPage,
    loadMore: flat.fetchNextPage,
  }
}
