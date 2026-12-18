import 'package:flutter/material.dart';

import '../../data/shop_profile_repository.dart';

class CustomerCareScreen extends StatelessWidget {
  const CustomerCareScreen({super.key, required this.profile});

  final ShopProfile profile;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Customer Care')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Card(
              margin: const EdgeInsets.all(20),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Contact ${profile.shopName}',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    const Text(
                        'Use the shop contact details saved in your profile for assistance.'),
                    const SizedBox(height: 20),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.person_outline),
                      title: const Text('Owner(s)'),
                      subtitle: Text(profile.ownerNames),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.phone_outlined),
                      title: const Text('Phone'),
                      subtitle: Text(profile.phonePrimary),
                    ),
                    if (profile.phoneAlternate?.isNotEmpty == true)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.phone_android_outlined),
                        title: const Text('Alternative phone'),
                        subtitle: Text(profile.phoneAlternate!),
                      ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.mail_outline),
                      title: const Text('Gmail'),
                      subtitle: Text(profile.gmail),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
