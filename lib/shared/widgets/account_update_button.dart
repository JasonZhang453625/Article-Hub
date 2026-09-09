import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/routes.dart';
import '../../features/settings/app_update_dialog.dart';
import '../providers/app_update_provider.dart';
import '../providers/locale_provider.dart';
import 'account_avatar.dart';
import 'app_update_button.dart';

class AccountUpdateButton extends ConsumerWidget {
  const AccountUpdateButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasUpdate =
        ref.watch(appUpdateControllerProvider).check?.updateAvailable == true;
    return SizedBox(
      width: 48,
      height: 48,
      child: hasUpdate
          ? AppUpdateButton(
              size: 48,
              onPressed: () => showAppUpdateDialog(context),
            )
          : IconButton(
              key: const ValueKey('account-button'),
              tooltip: ref.watch(stringsProvider).settingsAccount,
              onPressed: () => context.push(AppRoutes.settingsAccount),
              icon: const AccountAvatar(),
            ),
    );
  }
}
