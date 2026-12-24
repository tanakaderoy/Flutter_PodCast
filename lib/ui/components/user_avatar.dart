import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/features/account/domain/auth_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Profile photo, or the first initial.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.user, this.radius = 14});

  final AppUser user;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final photo = SafeUrl.httpsString(user.photoUrl);
    final name = user.displayName?.trim();
    final email = user.email?.trim();
    final source = (name != null && name.isNotEmpty)
        ? name
        : (email != null && email.isNotEmpty ? email : '?');
    final initial = source.characters.first.toUpperCase();
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        foregroundImage: photo == null
            ? null
            : CachedNetworkImageProvider(photo),
        child: Text(initial),
      ),
    );
  }
}
