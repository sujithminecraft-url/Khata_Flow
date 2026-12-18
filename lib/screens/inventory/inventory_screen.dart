import 'package:flutter/material.dart';

import '../../data/inventory_repository.dart';
import '../../data/shop_profile_repository.dart';
import '../../state/session_controller.dart';
import 'inventory_item_form_screen.dart';

enum _InventoryFilter { all, pendingCost, lowStock }

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.profile,
  });

  final InventoryRepository repository;
  final SessionController session;
  final ShopProfile profile;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _search = TextEditingController();
  List<InventoryItem> _items = const [];
  bool _loading = true;
  _InventoryFilter _filter = _InventoryFilter.all;
  String? _error;
  int _loadGeneration = 0;

  bool get _isOwner => widget.session.canViewSensitiveFinancials;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    if (!mounted) return;
    final generation = ++_loadGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.repository.list(
        searchTerm: _search.text,
        pendingCostReviewOnly:
            _filter == _InventoryFilter.pendingCost && _isOwner,
        lowStockOnly: _filter == _InventoryFilter.lowStock && _isOwner,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = 'Could not load inventory: $error';
        _loading = false;
      });
    }
  }

  Future<void> _openForm({
    InventoryItem? item,
    bool reviewPendingCost = false,
  }) async {
    if (item != null && !_isOwner) {
      await _restock(item);
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => InventoryItemFormScreen(
          repository: widget.repository,
          session: widget.session,
          profile: widget.profile,
          item: item,
          reviewPendingCost: reviewPendingCost,
        ),
      ),
    );
    if (changed == true && mounted) await _loadItems();
  }

  Future<void> _restock(InventoryItem item) async {
    final quantity = TextEditingController();
    String? error;
    final changed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Restock ${item.partNumberDisplay}'),
          content: TextField(
            controller: quantity,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Quantity to add',
              border: const OutlineInputBorder(),
              errorText: error,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final amount = double.tryParse(quantity.text.trim());
                if (amount == null || !amount.isFinite || amount <= 0) {
                  setDialogState(
                      () => error = 'Enter a quantity greater than zero.');
                  return;
                }
                try {
                  await widget.repository.restock(item.id, amount);
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  }
                } catch (restockError) {
                  setDialogState(
                    () => error = 'Could not restock item: $restockError',
                  );
                }
              },
              child: const Text('Add stock'),
            ),
          ],
        ),
      ),
    );
    quantity.dispose();
    if (changed == true && mounted) await _loadItems();
  }

  Future<void> _delete(InventoryItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete inventory item?'),
        content: Text(
          'Delete ${item.partNumberDisplay} (${item.partName})? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.delete(item.id);
      if (mounted) await _loadItems();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete item: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Inventory & Stock'),
          actions: [
            IconButton(
              tooltip: 'Add item',
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (_) => _loadItems(),
                decoration: InputDecoration(
                  labelText: 'Search part number or name',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _search.clear();
                      _loadItems();
                    },
                    icon: const Icon(Icons.clear),
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            if (_isOwner)
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('Pending cost review'),
                      selected: _filter == _InventoryFilter.pendingCost,
                      onSelected: (selected) => _setFilter(
                        selected
                            ? _InventoryFilter.pendingCost
                            : _InventoryFilter.all,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Low stock'),
                      selected: _filter == _InventoryFilter.lowStock,
                      onSelected: (selected) => _setFilter(
                        selected
                            ? _InventoryFilter.lowStock
                            : _InventoryFilter.all,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _filter == _InventoryFilter.all,
                      onSelected: (_) => _setFilter(_InventoryFilter.all),
                    ),
                  ],
                ),
              ),
            Expanded(child: _inventoryBody()),
          ],
        ),
      );

  void _setFilter(_InventoryFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    _loadItems();
  }

  Widget _inventoryBody() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _loadItems, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      return const Center(child: Text('No inventory items found.'));
    }
    return RefreshIndicator(
      onRefresh: _loadItems,
      child: ListView.builder(
        itemCount: _items.length,
        itemBuilder: (context, index) {
          final item = _items[index];
          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: ListTile(
              onTap: () => _openForm(
                item: item,
                reviewPendingCost: _isOwner && item.purchasePricePending,
              ),
              title: Text(
                '${item.partNumberDisplay} · ${item.partName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: _itemSubtitle(item),
              trailing: _isOwner
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_filter == _InventoryFilter.lowStock)
                          IconButton(
                            tooltip: 'Quick restock',
                            onPressed: () => _restock(item),
                            icon: const Icon(Icons.add_box_outlined),
                          ),
                        PopupMenuButton<String>(
                          onSelected: (action) {
                            if (action == 'review') {
                              _openForm(
                                item: item,
                                reviewPendingCost: true,
                              );
                            }
                            if (action == 'edit') _openForm(item: item);
                            if (action == 'restock') _restock(item);
                            if (action == 'delete') _delete(item);
                          },
                          itemBuilder: (_) => [
                            if (item.purchasePricePending)
                              const PopupMenuItem(
                                value: 'review',
                                child: Text('Review cost'),
                              ),
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit'),
                            ),
                            const PopupMenuItem(
                              value: 'restock',
                              child: Text('Restock'),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                          ],
                        ),
                      ],
                    )
                  : const Icon(Icons.add_box_outlined),
            ),
          );
        },
      ),
    );
  }

  Widget _itemSubtitle(InventoryItem item) {
    final details = <Widget>[
      Text(
        'Stock: ${item.currentStock} ${item.unit} · Selling: ${item.sellingPrice.toStringAsFixed(2)}',
      ),
    ];
    if (_isOwner && item.currentStock <= item.lowStockThreshold) {
      details.add(
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              visualDensity: VisualDensity.compact,
              label: Text('Low stock'),
            ),
          ),
        ),
      );
    }
    if (_isOwner && item.purchasePricePending) {
      details.add(
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Chip(
              visualDensity: VisualDensity.compact,
              label: Text('Pending cost review'),
            ),
          ),
        ),
      );
    } else if (_isOwner && item.purchasePrice != null) {
      details.add(
        Text(
          'Purchase: ${item.purchasePrice!.toStringAsFixed(2)} · '
          'Unit margin: ${(item.sellingPrice - item.purchasePrice!).toStringAsFixed(2)}',
        ),
      );
    }
    if (_isOwner && item.costReviewReason != null) {
      details.add(Text('Cost review: ${item.costReviewReason}'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: details,
    );
  }
}
