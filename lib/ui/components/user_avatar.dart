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
    final initial = (user.displayName ?? user.email ?? '?').characters.first;
    return CircleAvatar(
      radius: radius,
      foregroundImage: photo == null ? null : CachedNetworkImageProvider(photo),
      child: Text(initial.toUpperCase()),
    );
  }
}
