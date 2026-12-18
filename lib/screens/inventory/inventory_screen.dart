import 'package:flutter/material.dart';

import '../../data/inventory_repository.dart';
import '../../data/shop_profile_repository.dart';
import '../../state/session_controller.dart';
import 'inventory_item_form_screen.dart';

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
  bool _pendingOnly = false;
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
        pendingCostReviewOnly: _pendingOnly && _isOwner,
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

  Future<void> _openForm({InventoryItem? item}) async {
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
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    label: const Text('Pending cost review'),
                    selected: _pendingOnly,
                    onSelected: (selected) {
                      setState(() => _pendingOnly = selected);
                      _loadItems();
                    },
                  ),
                ),
              ),
            Expanded(child: _inventoryBody()),
          ],
        ),
      );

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
              onTap: () => _openForm(item: item),
              title: Text(
                '${item.partNumberDisplay} · ${item.partName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: _itemSubtitle(item),
              trailing: _isOwner
                  ? PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'edit') _openForm(item: item);
                        if (action == 'restock') _restock(item);
                        if (action == 'delete') _delete(item);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'restock', child: Text('Restock')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: details,
    );
  }
}
