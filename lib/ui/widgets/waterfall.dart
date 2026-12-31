import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../../core/i18n.dart';
import '../../core/theme.dart';
import '../../data/tag_labels.dart';
import '../../data/avatar_store.dart';
import '../../data/unified_card.dart';
import '../detail/detail_page.dart';
import 'net_image.dart';

/// 全站统一瀑布流引擎（PLAN §4.6/§10.1）
/// 单列列表卡：大标题 + owner/name 副行 + 标签 chips + 底部指标行；
/// 文本卡按真实行数撑开，不裁剪不强行等高。
class UnifiedWaterfall extends StatelessWidget {
  const UnifiedWaterfall({
    super.key,
    required this.cards,
    required this.columns,
    this.onLoadMore,
    this.controller,
    this.header,
    this.isLoadingMore = false,
    this.onRefresh,
    this.emptyText = '',
    this.trailing,
  });

  final List<dynamic> cards;
  final int columns;
  final VoidCallback? onLoadMore;
  final ScrollController? controller;
  final Widget? header;
  final bool isLoadingMore;
  final Future<void> Function()? onRefresh;
  final String emptyText;
  final List<Widget>? trailing;

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    final th = Theme.of(context);
    if (cards.isEmpty && !isLoadingMore) {
      return RefreshIndicator(
        onRefresh: () async => onRefresh?.call(),
        child: ListView(
          controller: controller,
          children: [
            if (header != null) header!,
            const SizedBox(height: 72),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.inbox_outlined,
                      size: 30, color: th.colorScheme.outline),
                  const SizedBox(height: 10),
                  Text(emptyText.isEmpty ? tr('暂无内容', 'No content') : emptyText,
                      style: th.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(height: 120),
          ],
        ),
      );
    }
    final items = <Widget>[
      ...cards.map((c) => CardTile(card: c, columns: columns)),
      if (isLoadingMore)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
        )
      else if (cards.isNotEmpty)
        const SizedBox(height: 24),
      ...?trailing,
    ];
    return RefreshIndicator(
      onRefresh: () async => onRefresh?.call(),
      child: CustomScrollView(
        controller: controller,
        slivers: [
          if (header != null) SliverToBoxAdapter(child: header!),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: CardSpec.pageMargin),
            sliver: SliverMasonryGrid(
              delegate: SliverChildListDelegate(items),
              gridDelegate: SliverSimpleGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns),
              mainAxisSpacing: CardSpec.gap,
              crossAxisSpacing: CardSpec.gap,
            ),
          ),
        ],
      ),
    );
  }
}

/// 单张卡片：参考样式列表卡（12pt 圆角、标题/副行/标签/指标）
class CardTile extends StatelessWidget {
  const CardTile({super.key, required this.card, required this.columns});
  // dynamic：UnifiedCard 数据
  final dynamic card;
  final int columns;

  @override
  Widget build(BuildContext context) {
    I18nScope.watch(context);
    if (card is UnifiedCard) {
      return _unifiedList(context, card as UnifiedCard);
    }
    return const SizedBox.shrink();
  }

  Widget _container(BuildContext context, {required Widget child, VoidCallback? onTap}) {
    return RepaintBoundary(
      child: Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          child: child,
        ),
      ),
    );
  }

  /// 列表模式卡片（参考样式，魔搭/HF 通用）：
  /// 大标题 → 全名灰字副行 → 标签 chips（最多4个，超出显示 …）→
  /// 底部信息行：作者头像+名称 | 发布时间 | 下载数 | 点赞数
  Widget _unifiedList(BuildContext context, UnifiedCard c) {
    final th = Theme.of(context);
    final cs = th.colorScheme;
    String? metric(String key) {
      for (final m in c.metrics) {
        if (m.$1 == key) return m.$2;
      }
      return null;
    }

    final downloads = metric('download');
    final likes = metric('heart') ?? metric('star');
    final showOverflow = c.tags.length > 4;
    final sizeLabel = [c.paramsText, c.sizeText]
        .where((e) => e.isNotEmpty)
        .join(' · ');
    final authorName = c.authorLabel.isNotEmpty
        ? c.authorLabel
        : (c.author.isEmpty ? tr('未知作者', 'Unknown author') : c.author);
    return _container(
      context,
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DetailPage.forCard(c))),
      child: Padding(
        padding: const EdgeInsets.all(CardSpec.innerPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 模型名（大标题）+ 右侧体积/参数量角标（拿不到数据时不占位）
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(c.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: th.textTheme.titleMedium),
                ),
                if (sizeLabel.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  _sizeBadge(context, sizeLabel),
                ],
              ],
            ),
            // 全名/副行（灰字）
            if (c.subtitle.isNotEmpty && c.subtitle != c.title)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(c.subtitle,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: th.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant)),
              ),
            // 标签 chips：最多 4 个，超出折叠为 …
            if (c.tags.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 6, runSpacing: 4,
                  children: [
                    ...c.tags
                        .take(4)
                        .map((t) => _chip(context, isEn ? localizeTag(t) : t)),
                    if (showOverflow) _chip(context, '…'),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            // 底部信息行：作者头像+名称，右侧时间 / 下载 / 点赞（弱化图标，不用竖线分隔）
            Row(
              children: [
                _avatar(context, c),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    authorName,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: th.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurface),
                  ),
                ),
                if (c.timeText.isNotEmpty)
                  _meta(context, Icons.schedule, c.timeText),
                if (downloads != null)
                  _meta(context, Icons.download_outlined, downloads),
                if (likes != null)
                  _meta(context, Icons.favorite_border, likes),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 底部指标：12pt 弱化图标 + 数字，统一 8dp 间距
  Widget _meta(BuildContext context, IconData icon, String text) {
    final th = Theme.of(context);
    final color = th.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 3),
          Text(text, style: th.textTheme.labelSmall?.copyWith(color: color)),
        ],
      ),
    );
  }

  /// 作者头像：有 URL 用网络图（圆形 18px，按 2x 解码取小图），否则回退首字符。
  /// HF 列表接口不带头像，按需向 AvatarStore 取（有缓存与并发上限），
  /// 取到后通过 ListenableBuilder 自动刷新，不阻塞首屏。
  Widget _avatar(BuildContext context, UnifiedCard c) {
    return ListenableBuilder(
      listenable: AvatarStore.I,
      builder: (context, _) {
        const size = 18.0;
        var url = c.authorAvatar;
        if ((url == null || url.isEmpty) && c.source == 'HF') {
          url = AvatarStore.I.urlFor(c.author);
          if (url == null && c.author.isNotEmpty &&
              !AvatarStore.I.isResolved(c.author)) {
            AvatarStore.I.ensureOne(c.author);
          }
        }
        if (url != null && url.isNotEmpty) {
          // 18dp 头像按 2x 解码（≈36px），不再为小圆点拉原图
          return AvatarImg(
            url: url,
            size: size,
            radius: BorderRadius.circular(size / 2),
            initial: c.author,
          );
        }
        return _initialAvatar(context, c, size);
      },
    );
  }

  Widget _initialAvatar(BuildContext context, UnifiedCard c, double size) {
    final th = Theme.of(context);
    final ch = c.author.isEmpty ? '?' : c.author.characters.first;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: th.colorScheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Text(ch,
          style: TextStyle(
              fontSize: size * 0.55,
              color: th.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.w600)),
    );
  }

  /// 体积 / 参数量角标（标题右侧）：`7B · 14.2 GB`
  Widget _sizeBadge(BuildContext context, String text) {
    final th = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: th.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text,
          style: th.textTheme.labelSmall
              ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
    );
  }

  Widget _chip(BuildContext context, String text) {
    final th = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: th.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Text(text,
          style: th.textTheme.labelSmall
              ?.copyWith(color: th.colorScheme.onSurfaceVariant)),
    );
  }
}