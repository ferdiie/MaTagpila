// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'firestore_services.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$firebaseAuthHash() => r'8f84097cccd00af817397c1715c5f537399ba780';

/// See also [firebaseAuth].
@ProviderFor(firebaseAuth)
final firebaseAuthProvider = AutoDisposeProvider<FirebaseAuth>.internal(
  firebaseAuth,
  name: r'firebaseAuthProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$firebaseAuthHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef FirebaseAuthRef = AutoDisposeProviderRef<FirebaseAuth>;
String _$firebaseFirestoreHash() => r'eca974fdc891fcd3f9586742678f47582b20adec';

/// See also [firebaseFirestore].
@ProviderFor(firebaseFirestore)
final firebaseFirestoreProvider =
    AutoDisposeProvider<FirebaseFirestore>.internal(
  firebaseFirestore,
  name: r'firebaseFirestoreProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$firebaseFirestoreHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef FirebaseFirestoreRef = AutoDisposeProviderRef<FirebaseFirestore>;
String _$authStateChangesHash() => r'7e2230d665098f97101510d80be5c9dd82d44903';

/// See also [authStateChanges].
@ProviderFor(authStateChanges)
final authStateChangesProvider = AutoDisposeStreamProvider<User?>.internal(
  authStateChanges,
  name: r'authStateChangesProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$authStateChangesHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef AuthStateChangesRef = AutoDisposeStreamProviderRef<User?>;
String _$currentUserProfileDataHash() =>
    r'0a4d703ff67896f92de5019675c0b238ca06c21a';

/// Firestore `users/{uid}` for the signed-in account (role, storeId, storeName).
///
/// Only server-confirmed snapshots are emitted. Right after sign-up the app
/// writes this document locally first; the security rules read the committed
/// copy, so acting on the local one would send queries the rules reject.
///
/// Copied from [currentUserProfileData].
@ProviderFor(currentUserProfileData)
final currentUserProfileDataProvider =
    AutoDisposeStreamProvider<Map<String, dynamic>?>.internal(
  currentUserProfileData,
  name: r'currentUserProfileDataProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$currentUserProfileDataHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef CurrentUserProfileDataRef
    = AutoDisposeStreamProviderRef<Map<String, dynamic>?>;
String _$effectiveStoreIdHash() => r'e8762c70f6031212a3b87c3faeada28936f2e323';

/// Owner uid this session operates under (admin: own uid; cashier: owner uid).
///
/// Empty until the `users/{uid}` profile exists on the server. Every rule
/// check depends on that document, so store-scoped queries started earlier
/// (e.g. in the moment after sign-up) would fail with permission-denied and
/// never retry. Callers already treat an empty id as "not ready yet".
///
/// Copied from [effectiveStoreId].
@ProviderFor(effectiveStoreId)
final effectiveStoreIdProvider = AutoDisposeProvider<String>.internal(
  effectiveStoreId,
  name: r'effectiveStoreIdProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$effectiveStoreIdHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef EffectiveStoreIdRef = AutoDisposeProviderRef<String>;
String _$isStoreAdminHash() => r'71f09a2e5031a8186352025c5caaefb07028c725';

/// True when profile says store owner (not a cashier attendant).
///
/// Copied from [isStoreAdmin].
@ProviderFor(isStoreAdmin)
final isStoreAdminProvider = AutoDisposeProvider<bool>.internal(
  isStoreAdmin,
  name: r'isStoreAdminProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$isStoreAdminHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef IsStoreAdminRef = AutoDisposeProviderRef<bool>;
String _$authServiceHash() => r'ac0fb87c9db72a1b3f29aaf90428ac20b82a7b4e';

/// See also [authService].
@ProviderFor(authService)
final authServiceProvider = AutoDisposeProvider<AuthService>.internal(
  authService,
  name: r'authServiceProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$authServiceHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef AuthServiceRef = AutoDisposeProviderRef<AuthService>;
String _$pricesServiceHash() => r'0dac6fc7faf4c215b186db8c533c4b5a11ffb0d7';

/// See also [pricesService].
@ProviderFor(pricesService)
final pricesServiceProvider = AutoDisposeProvider<PricesService>.internal(
  pricesService,
  name: r'pricesServiceProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$pricesServiceHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef PricesServiceRef = AutoDisposeProviderRef<PricesService>;
String _$allPricesStreamHash() => r'3635501c68bbd7a1901bbc95087ae1b5e8e2481a';

/// See also [allPricesStream].
@ProviderFor(allPricesStream)
final allPricesStreamProvider =
    AutoDisposeStreamProvider<List<PriceItem>>.internal(
  allPricesStream,
  name: r'allPricesStreamProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$allPricesStreamHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef AllPricesStreamRef = AutoDisposeStreamProviderRef<List<PriceItem>>;
String _$storePricesStreamHash() => r'bf2fc0cce44f190bc43ac353a771331ab26f04c3';

/// POS, price checker, and dashboard use this — scoped to the owner store.
///
/// Copied from [storePricesStream].
@ProviderFor(storePricesStream)
final storePricesStreamProvider =
    AutoDisposeStreamProvider<List<PriceItem>>.internal(
  storePricesStream,
  name: r'storePricesStreamProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$storePricesStreamHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef StorePricesStreamRef = AutoDisposeStreamProviderRef<List<PriceItem>>;
String _$myPricesStreamHash() => r'2bfd8285a3a22c9b7078acaeb2708c2544cbbe9b';

/// See also [myPricesStream].
@ProviderFor(myPricesStream)
final myPricesStreamProvider =
    AutoDisposeStreamProvider<List<PriceItem>>.internal(
  myPricesStream,
  name: r'myPricesStreamProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$myPricesStreamHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef MyPricesStreamRef = AutoDisposeStreamProviderRef<List<PriceItem>>;
String _$transactionsServiceHash() =>
    r'a307927d555da4c5658c5657454db4d037893397';

/// See also [transactionsService].
@ProviderFor(transactionsService)
final transactionsServiceProvider =
    AutoDisposeProvider<TransactionsService>.internal(
  transactionsService,
  name: r'transactionsServiceProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$transactionsServiceHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef TransactionsServiceRef = AutoDisposeProviderRef<TransactionsService>;
String _$userTransactionsStreamHash() =>
    r'7a0b8163e7aa99b90f7f20befc3a1282d396b569';

/// See also [userTransactionsStream].
@ProviderFor(userTransactionsStream)
final userTransactionsStreamProvider =
    AutoDisposeStreamProvider<List<TransactionModel>>.internal(
  userTransactionsStream,
  name: r'userTransactionsStreamProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$userTransactionsStreamHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef UserTransactionsStreamRef
    = AutoDisposeStreamProviderRef<List<TransactionModel>>;
String _$userStoreNameHash() => r'46b89f2b6c0b06e5ff76e516d52c2e9ab845ebb8';

/// See also [userStoreName].
@ProviderFor(userStoreName)
final userStoreNameProvider = AutoDisposeFutureProvider<String>.internal(
  userStoreName,
  name: r'userStoreNameProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$userStoreNameHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef UserStoreNameRef = AutoDisposeFutureProviderRef<String>;
String _$appUserHash() => r'8f24de3b0535b3d7984ce42db5a66b1b1d0f3d99';

/// See also [appUser].
@ProviderFor(appUser)
final appUserProvider = AutoDisposeStreamProvider<AppUser?>.internal(
  appUser,
  name: r'appUserProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$appUserHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef AppUserRef = AutoDisposeStreamProviderRef<AppUser?>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
