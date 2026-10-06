//
//  Generated code. Do not modify.
//  source: cusf/mainchain/v1/bip360.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// The four P2QH spend schemes: three single-signature leaves (Schnorr,
/// ML-DSA-44, SLH-DSA) plus the hybrid EC+SLH leaf that requires both.
class P2qhScheme extends $pb.ProtobufEnum {
  static const P2qhScheme P2QH_SCHEME_UNSPECIFIED = P2qhScheme._(0, _omitEnumNames ? '' : 'P2QH_SCHEME_UNSPECIFIED');
  static const P2qhScheme P2QH_SCHEME_SCHNORR = P2qhScheme._(1, _omitEnumNames ? '' : 'P2QH_SCHEME_SCHNORR');
  static const P2qhScheme P2QH_SCHEME_MLDSA = P2qhScheme._(2, _omitEnumNames ? '' : 'P2QH_SCHEME_MLDSA');
  static const P2qhScheme P2QH_SCHEME_SLH = P2qhScheme._(3, _omitEnumNames ? '' : 'P2QH_SCHEME_SLH');
  static const P2qhScheme P2QH_SCHEME_HYBRID_EC_SLH = P2qhScheme._(4, _omitEnumNames ? '' : 'P2QH_SCHEME_HYBRID_EC_SLH');

  static const $core.List<P2qhScheme> values = <P2qhScheme> [
    P2QH_SCHEME_UNSPECIFIED,
    P2QH_SCHEME_SCHNORR,
    P2QH_SCHEME_MLDSA,
    P2QH_SCHEME_SLH,
    P2QH_SCHEME_HYBRID_EC_SLH,
  ];

  static final $core.Map<$core.int, P2qhScheme> _byValue = $pb.ProtobufEnum.initByValue(values);
  static P2qhScheme? valueOf($core.int value) => _byValue[value];

  const P2qhScheme._($core.int v, $core.String n) : super(v, n);
}

class VaultOutput_State extends $pb.ProtobufEnum {
  static const VaultOutput_State STATE_UNSPECIFIED = VaultOutput_State._(0, _omitEnumNames ? '' : 'STATE_UNSPECIFIED');
  static const VaultOutput_State STATE_VAULTED = VaultOutput_State._(1, _omitEnumNames ? '' : 'STATE_VAULTED');
  static const VaultOutput_State STATE_UNVAULTING = VaultOutput_State._(2, _omitEnumNames ? '' : 'STATE_UNVAULTING');
  static const VaultOutput_State STATE_UNVAULT_READY = VaultOutput_State._(3, _omitEnumNames ? '' : 'STATE_UNVAULT_READY');

  static const $core.List<VaultOutput_State> values = <VaultOutput_State> [
    STATE_UNSPECIFIED,
    STATE_VAULTED,
    STATE_UNVAULTING,
    STATE_UNVAULT_READY,
  ];

  static final $core.Map<$core.int, VaultOutput_State> _byValue = $pb.ProtobufEnum.initByValue(values);
  static VaultOutput_State? valueOf($core.int value) => _byValue[value];

  const VaultOutput_State._($core.int v, $core.String n) : super(v, n);
}


const _omitEnumNames = $core.bool.fromEnvironment('protobuf.omit_enum_names');
