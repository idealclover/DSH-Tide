import 'together.dart';

/// A read-only snapshot of the current computer's Together favorites.
/// Two providers can expose the same model id.
class ModelFavorites {
  ModelFavorites(Iterable<LaunchModel> models)
    : _items = List.unmodifiable(
        {for (final model in models) model.key: model}.values,
      );

  final List<LaunchModel> _items;

  List<LaunchModel> visible(Iterable<String> enabled) => List.unmodifiable(
    _items.where((model) => enabled.contains(model.engine)),
  );
}
