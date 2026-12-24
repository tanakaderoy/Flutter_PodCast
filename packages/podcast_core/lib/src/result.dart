import 'dart:async';

import 'package:meta/meta.dart';

/// Outcome of an operation that can fail in an expected way (network, parsing).
///
/// Repositories return [Result]s instead of throwing across their boundary.
sealed class Result<T> {
  const Result();

  /// The value for [Ok], otherwise `null`.
  T? get valueOrNull => switch (this) {
    Ok<T>(:final value) => value,
    Err<T>() => null,
  };

  /// The failure for [Err], otherwise `null`.
  Failure? get failureOrNull => switch (this) {
    Ok<T>() => null,
    Err<T>(:final failure) => failure,
  };

  bool get isOk => this is Ok<T>;

  /// Transforms the success value, keeping failures as they are.
  Result<R> map<R>(R Function(T value) transform) => switch (this) {
    Ok<T>(:final value) => Ok<R>(transform(value)),
    Err<T>(:final failure) => Err<R>(failure),
  };

  /// Returns the value or throws the [Failure].
  T getOrThrow() => switch (this) {
    Ok<T>(:final value) => value,
    Err<T>(:final failure) => throw failure,
  };
}

@immutable
final class Ok<T> extends Result<T> {
  const Ok(this.value);

  final T value;

  @override
  bool operator ==(Object other) => other is Ok<T> && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'Ok($value)';
}

@immutable
final class Err<T> extends Result<T> {
  const Err(this.failure);

  final Failure failure;

  @override
  bool operator ==(Object other) => other is Err<T> && other.failure == failure;

  @override
  int get hashCode => failure.hashCode;

  @override
  String toString() => 'Err($failure)';
}

/// Expected failure kinds. Exhaustive `switch` in the UI maps them to messages.
sealed class Failure implements Exception {
  const Failure();

  /// A short, user-presentable description.
  String get message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The request did not reach the server or timed out.
final class NetworkFailure extends Failure {
  const NetworkFailure(this.cause);

  final Object cause;

  @override
  String get message => 'Network error. Check your connection.';
}

/// The server answered with a non-success status code.
final class HttpStatusFailure extends Failure {
  const HttpStatusFailure(this.statusCode, this.uri);

  final int statusCode;
  final Uri uri;

  @override
  String get message => 'Server error ($statusCode).';
}

/// The response could not be understood.
final class ParseFailure extends Failure {
  const ParseFailure(this.message);

  @override
  final String message;
}

/// The server sent more data than allowed.
final class ResponseTooLargeFailure extends Failure {
  const ResponseTooLargeFailure(this.maxBytes);

  final int maxBytes;

  @override
  String get message => 'The response was too large.';
}

/// The requested item does not exist.
final class NotFoundFailure extends Failure {
  const NotFoundFailure([this.what = 'Item']);

  final String what;

  @override
  String get message => '$what not found.';
}

/// The user canceled the operation.
final class CanceledFailure extends Failure {
  const CanceledFailure();

  @override
  String get message => 'Canceled.';
}

/// Anything else; a bug or an unexpected platform error.
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure(this.error, [this.stackTrace]);

  final Object error;
  final StackTrace? stackTrace;

  @override
  String get message => 'Something went wrong.';
}

/// Runs [body] and wraps its outcome: a thrown [Failure] becomes [Err] as-is,
/// any other error becomes [Err] with an [UnexpectedFailure].
Future<Result<T>> guardAsync<T>(Future<T> Function() body) async {
  try {
    return Ok(await body());
  } on Failure catch (f) {
    return Err(f);
  } catch (e, s) {
    return Err(UnexpectedFailure(e, s));
  }
}
