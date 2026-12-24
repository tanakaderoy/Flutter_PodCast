import 'package:material_ui/material_ui.dart';

void main() => runApp(const PodcastApp());

class PodcastApp extends StatelessWidget {
  const PodcastApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Podcasts',
      home: Scaffold(body: Center(child: Text('Podcasts'))),
    );
  }
}
