import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The three WindChat work areas hosted in the native mobile shell.
enum WebWorkspaceSurface {
  messages('messages'),
  meetings('meetings'),
  documents('documents'),
  community('community'),
  feedback('community', query: {'tab': 'feedback'}),
  pluginPlaza('plugins'),
  releases('releases'),
  product('product');

  const WebWorkspaceSurface(this.route, {this.query = const {}});

  /// Route below the WindChat web origin.
  final String route;

  /// Extra query parameters needed by a standalone Chat surface.
  final Map<String, String> query;

  String get id => name;
}

class WebWorkspaceController extends Notifier<WebWorkspaceSurface?> {
  @override
  WebWorkspaceSurface? build() => null;

  void open(WebWorkspaceSurface surface) => state = surface;

  void close() => state = null;

  void toggle(WebWorkspaceSurface surface) {
    state = state == surface ? null : surface;
  }
}

final webWorkspaceProvider = NotifierProvider<WebWorkspaceController, WebWorkspaceSurface?>(WebWorkspaceController.new);
