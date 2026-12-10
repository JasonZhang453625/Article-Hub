import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config/routes.dart';
import '../../features/settings/app_update_dialog.dart';
import '../providers/app_update_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/locale_provider.dart';
import 'app_update_button.dart';
import 'glass_surface.dart';

class AccountUpdateButton extends ConsumerWidget {
  const AccountUpdateButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasUpdate =
        ref.watch(appUpdateControllerProvider).check?.updateAvailable == true;
    final loggedIn = ref.watch(isLoggedInProvider);
    final email = ref.watch(currentEmailProvider)?.trim() ?? '';
    final primary = Theme.of(context).colorScheme.primary;

    return SizedBox(
      width: 48,
      height: 48,
      child: hasUpdate
          ? AppUpdateButton(
              size: 48,
              onPressed: () => showAppUpdateDialog(context),
            )
          : GlassButton(
              key: const ValueKey('account-button'),
              iconOnly: true,
              dimension: 48,
              material: GlassMaterial.tinted,
              tintColor: primary,
              foregroundColor: Colors.white,
              tooltip: ref.watch(stringsProvider).settingsAccount,
              onPressed: () => context.push(AppRoutes.settingsAccount),
              child: loggedIn && email.isNotEmpty
                  ? Text(
                      email.characters.first.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.person_rounded,
                      size: 22,
                      color: Colors.white,
                    ),
            ),
    );
  }
}
