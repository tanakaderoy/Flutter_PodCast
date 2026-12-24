import 'package:material_ui/material_ui.dart';

/// The avatar button at the end of every top-level app bar; opens Settings.
/// Shows the account photo once sign-in lands (#19).
class AccountAction extends StatelessWidget {
  const AccountAction({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Settings and account',
      icon: const Icon(Icons.account_circle_outlined),
      onPressed: onPressed,
    );
  }
}
