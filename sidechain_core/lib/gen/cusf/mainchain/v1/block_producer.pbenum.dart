// This is a generated file - do not edit.
//
// Generated from cusf/mainchain/v1/block_producer.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// How the block producer votes (BIP300 M2) on sidechain proposals it holds no
/// explicit `SetSidechainAck` ACK for.
///
/// Proposals for an occupied sidechain slot are kept apart from proposals for an
/// empty one: activating a proposal for an occupied slot evicts the sidechain
/// sitting there (BIP300 M2, used-slot activation), so "ACK every new sidechain"
/// and "ACK every proposal in sight" are deliberately different policies.
class AckAllProposalsPolicy extends $pb.ProtobufEnum {
  static const AckAllProposalsPolicy ACK_ALL_PROPOSALS_POLICY_UNSPECIFIED =
      AckAllProposalsPolicy._(0, _omitEnumNames ? '' : 'ACK_ALL_PROPOSALS_POLICY_UNSPECIFIED');

  /// Emit only the ACKs set via `SetSidechainAck`.
  static const AckAllProposalsPolicy ACK_ALL_PROPOSALS_POLICY_NONE =
      AckAllProposalsPolicy._(1, _omitEnumNames ? '' : 'ACK_ALL_PROPOSALS_POLICY_NONE');

  /// Additionally ACK every proposal for a sidechain slot that no active
  /// sidechain occupies. Proposals that would replace an active sidechain are
  /// left to `SetSidechainAck`.
  static const AckAllProposalsPolicy ACK_ALL_PROPOSALS_POLICY_NEW_SLOTS =
      AckAllProposalsPolicy._(2, _omitEnumNames ? '' : 'ACK_ALL_PROPOSALS_POLICY_NEW_SLOTS');

  /// Additionally ACK every proposal, including ones that would replace the
  /// sidechain currently occupying a slot.
  static const AckAllProposalsPolicy ACK_ALL_PROPOSALS_POLICY_ALL =
      AckAllProposalsPolicy._(3, _omitEnumNames ? '' : 'ACK_ALL_PROPOSALS_POLICY_ALL');

  static const $core.List<AckAllProposalsPolicy> values = <AckAllProposalsPolicy>[
    ACK_ALL_PROPOSALS_POLICY_UNSPECIFIED,
    ACK_ALL_PROPOSALS_POLICY_NONE,
    ACK_ALL_PROPOSALS_POLICY_NEW_SLOTS,
    ACK_ALL_PROPOSALS_POLICY_ALL,
  ];

  static final $core.List<AckAllProposalsPolicy?> _byValue = $pb.ProtobufEnum.$_initByValueList(values, 3);
  static AckAllProposalsPolicy? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const AckAllProposalsPolicy._(super.value, super.name);
}

/// How the block producer votes (BIP300 M4) on the withdrawal bundles pending
/// for each active sidechain.
///
/// An M4 carries one vote per active sidechain: abstain, alarm (downvote every
/// bundle currently carrying positive votes), or the index of the single bundle
/// to upvote. Upvoting one bundle downvotes that sidechain's others, so a
/// sidechain can back at most one bundle per block.
class WithdrawalBundlePolicy extends $pb.ProtobufEnum {
  static const WithdrawalBundlePolicy WITHDRAWAL_BUNDLE_POLICY_UNSPECIFIED =
      WithdrawalBundlePolicy._(0, _omitEnumNames ? '' : 'WITHDRAWAL_BUNDLE_POLICY_UNSPECIFIED');

  /// Abstain for every sidechain. Bundles ACKed via `SetWithdrawalBundleAck`
  /// are still upvoted.
  static const WithdrawalBundlePolicy WITHDRAWAL_BUNDLE_POLICY_NONE =
      WithdrawalBundlePolicy._(1, _omitEnumNames ? '' : 'WITHDRAWAL_BUNDLE_POLICY_NONE');

  /// Upvote the first pending bundle this node holds the transaction for --
  /// one it proposed or had broadcast through it. Abstain for a sidechain
  /// whose pending bundles are all strangers'.
  static const WithdrawalBundlePolicy WITHDRAWAL_BUNDLE_POLICY_KNOWN =
      WithdrawalBundlePolicy._(2, _omitEnumNames ? '' : 'WITHDRAWAL_BUNDLE_POLICY_KNOWN');

  /// Upvote each sidechain's first pending bundle, whoever proposed it.
  static const WithdrawalBundlePolicy WITHDRAWAL_BUNDLE_POLICY_ALL =
      WithdrawalBundlePolicy._(3, _omitEnumNames ? '' : 'WITHDRAWAL_BUNDLE_POLICY_ALL');

  /// Alarm every sidechain: downvote every bundle carrying positive votes,
  /// backing none of them.
  static const WithdrawalBundlePolicy WITHDRAWAL_BUNDLE_POLICY_ALARM =
      WithdrawalBundlePolicy._(4, _omitEnumNames ? '' : 'WITHDRAWAL_BUNDLE_POLICY_ALARM');

  static const $core.List<WithdrawalBundlePolicy> values = <WithdrawalBundlePolicy>[
    WITHDRAWAL_BUNDLE_POLICY_UNSPECIFIED,
    WITHDRAWAL_BUNDLE_POLICY_NONE,
    WITHDRAWAL_BUNDLE_POLICY_KNOWN,
    WITHDRAWAL_BUNDLE_POLICY_ALL,
    WITHDRAWAL_BUNDLE_POLICY_ALARM,
  ];

  static final $core.List<WithdrawalBundlePolicy?> _byValue = $pb.ProtobufEnum.$_initByValueList(values, 4);
  static WithdrawalBundlePolicy? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const WithdrawalBundlePolicy._(super.value, super.name);
}

const $core.bool _omitEnumNames = $core.bool.fromEnvironment('protobuf.omit_enum_names');
