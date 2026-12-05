//
//  Generated code. Do not modify.
//  source: sztafeta.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:core' as $core;

import 'package:fixnum/fixnum.dart' as $fixnum;
import 'package:protobuf/protobuf.dart' as $pb;

import 'sztafeta.pbenum.dart';

export 'sztafeta.pbenum.dart';

class SignedEvent extends $pb.GeneratedMessage {
  factory SignedEvent({
    $core.List<$core.int>? body,
    $core.List<$core.int>? sig,
  }) {
    final $result = create();
    if (body != null) {
      $result.body = body;
    }
    if (sig != null) {
      $result.sig = sig;
    }
    return $result;
  }
  SignedEvent._() : super();
  factory SignedEvent.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SignedEvent.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SignedEvent', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'body', $pb.PbFieldType.OY)
    ..a<$core.List<$core.int>>(2, _omitFieldNames ? '' : 'sig', $pb.PbFieldType.OY)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SignedEvent clone() => SignedEvent()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SignedEvent copyWith(void Function(SignedEvent) updates) => super.copyWith((message) => updates(message as SignedEvent)) as SignedEvent;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SignedEvent create() => SignedEvent._();
  SignedEvent createEmptyInstance() => create();
  static $pb.PbList<SignedEvent> createRepeated() => $pb.PbList<SignedEvent>();
  @$core.pragma('dart2js:noInline')
  static SignedEvent getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SignedEvent>(create);
  static SignedEvent? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get body => $_getN(0);
  @$pb.TagNumber(1)
  set body($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasBody() => $_has(0);
  @$pb.TagNumber(1)
  void clearBody() => clearField(1);

  @$pb.TagNumber(2)
  $core.List<$core.int> get sig => $_getN(1);
  @$pb.TagNumber(2)
  set sig($core.List<$core.int> v) { $_setBytes(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasSig() => $_has(1);
  @$pb.TagNumber(2)
  void clearSig() => clearField(2);
}

enum EventBody_Payload {
  keyGrant, 
  keyRevoked, 
  siteUpsert, 
  siteStatus, 
  need, 
  order, 
  proposal, 
  proposalAnswer, 
  orderProgress, 
  deliveryConfirmed, 
  obstruction, 
  chat, 
  announcement, 
  beacon, 
  stockSet, 
  offerIssued, 
  offerAnswered, 
  vehicleAvail, 
  notSet
}

class EventBody extends $pb.GeneratedMessage {
  factory EventBody({
    $core.List<$core.int>? author,
    $fixnum.Int64? seq,
    $fixnum.Int64? hlc,
    $core.int? ttlS,
    KeyGrant? keyGrant,
    KeyRevoked? keyRevoked,
    SiteUpsert? siteUpsert,
    SiteStatusSet? siteStatus,
    NeedReported? need,
    OrderSet? order,
    Proposal? proposal,
    ProposalAnswer? proposalAnswer,
    OrderProgress? orderProgress,
    DeliveryConfirmed? deliveryConfirmed,
    ObstructionObs? obstruction,
    ChatMessage? chat,
    Announcement? announcement,
    PositionBeacon? beacon,
    StockSet? stockSet,
    OfferIssued? offerIssued,
    OfferAnswered? offerAnswered,
    VehicleAvailability? vehicleAvail,
  }) {
    final $result = create();
    if (author != null) {
      $result.author = author;
    }
    if (seq != null) {
      $result.seq = seq;
    }
    if (hlc != null) {
      $result.hlc = hlc;
    }
    if (ttlS != null) {
      $result.ttlS = ttlS;
    }
    if (keyGrant != null) {
      $result.keyGrant = keyGrant;
    }
    if (keyRevoked != null) {
      $result.keyRevoked = keyRevoked;
    }
    if (siteUpsert != null) {
      $result.siteUpsert = siteUpsert;
    }
    if (siteStatus != null) {
      $result.siteStatus = siteStatus;
    }
    if (need != null) {
      $result.need = need;
    }
    if (order != null) {
      $result.order = order;
    }
    if (proposal != null) {
      $result.proposal = proposal;
    }
    if (proposalAnswer != null) {
      $result.proposalAnswer = proposalAnswer;
    }
    if (orderProgress != null) {
      $result.orderProgress = orderProgress;
    }
    if (deliveryConfirmed != null) {
      $result.deliveryConfirmed = deliveryConfirmed;
    }
    if (obstruction != null) {
      $result.obstruction = obstruction;
    }
    if (chat != null) {
      $result.chat = chat;
    }
    if (announcement != null) {
      $result.announcement = announcement;
    }
    if (beacon != null) {
      $result.beacon = beacon;
    }
    if (stockSet != null) {
      $result.stockSet = stockSet;
    }
    if (offerIssued != null) {
      $result.offerIssued = offerIssued;
    }
    if (offerAnswered != null) {
      $result.offerAnswered = offerAnswered;
    }
    if (vehicleAvail != null) {
      $result.vehicleAvail = vehicleAvail;
    }
    return $result;
  }
  EventBody._() : super();
  factory EventBody.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory EventBody.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static const $core.Map<$core.int, EventBody_Payload> _EventBody_PayloadByTag = {
    10 : EventBody_Payload.keyGrant,
    11 : EventBody_Payload.keyRevoked,
    12 : EventBody_Payload.siteUpsert,
    13 : EventBody_Payload.siteStatus,
    14 : EventBody_Payload.need,
    15 : EventBody_Payload.order,
    17 : EventBody_Payload.proposal,
    18 : EventBody_Payload.proposalAnswer,
    19 : EventBody_Payload.orderProgress,
    20 : EventBody_Payload.deliveryConfirmed,
    21 : EventBody_Payload.obstruction,
    23 : EventBody_Payload.chat,
    24 : EventBody_Payload.announcement,
    25 : EventBody_Payload.beacon,
    40 : EventBody_Payload.stockSet,
    41 : EventBody_Payload.offerIssued,
    42 : EventBody_Payload.offerAnswered,
    43 : EventBody_Payload.vehicleAvail,
    0 : EventBody_Payload.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'EventBody', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..oo(0, [10, 11, 12, 13, 14, 15, 17, 18, 19, 20, 21, 23, 24, 25, 40, 41, 42, 43])
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'author', $pb.PbFieldType.OY)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'seq', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$fixnum.Int64>(3, _omitFieldNames ? '' : 'hlc', $pb.PbFieldType.OF6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'ttlS', $pb.PbFieldType.OU3)
    ..aOM<KeyGrant>(10, _omitFieldNames ? '' : 'keyGrant', subBuilder: KeyGrant.create)
    ..aOM<KeyRevoked>(11, _omitFieldNames ? '' : 'keyRevoked', subBuilder: KeyRevoked.create)
    ..aOM<SiteUpsert>(12, _omitFieldNames ? '' : 'siteUpsert', subBuilder: SiteUpsert.create)
    ..aOM<SiteStatusSet>(13, _omitFieldNames ? '' : 'siteStatus', subBuilder: SiteStatusSet.create)
    ..aOM<NeedReported>(14, _omitFieldNames ? '' : 'need', subBuilder: NeedReported.create)
    ..aOM<OrderSet>(15, _omitFieldNames ? '' : 'order', subBuilder: OrderSet.create)
    ..aOM<Proposal>(17, _omitFieldNames ? '' : 'proposal', subBuilder: Proposal.create)
    ..aOM<ProposalAnswer>(18, _omitFieldNames ? '' : 'proposalAnswer', subBuilder: ProposalAnswer.create)
    ..aOM<OrderProgress>(19, _omitFieldNames ? '' : 'orderProgress', subBuilder: OrderProgress.create)
    ..aOM<DeliveryConfirmed>(20, _omitFieldNames ? '' : 'deliveryConfirmed', subBuilder: DeliveryConfirmed.create)
    ..aOM<ObstructionObs>(21, _omitFieldNames ? '' : 'obstruction', subBuilder: ObstructionObs.create)
    ..aOM<ChatMessage>(23, _omitFieldNames ? '' : 'chat', subBuilder: ChatMessage.create)
    ..aOM<Announcement>(24, _omitFieldNames ? '' : 'announcement', subBuilder: Announcement.create)
    ..aOM<PositionBeacon>(25, _omitFieldNames ? '' : 'beacon', subBuilder: PositionBeacon.create)
    ..aOM<StockSet>(40, _omitFieldNames ? '' : 'stockSet', subBuilder: StockSet.create)
    ..aOM<OfferIssued>(41, _omitFieldNames ? '' : 'offerIssued', subBuilder: OfferIssued.create)
    ..aOM<OfferAnswered>(42, _omitFieldNames ? '' : 'offerAnswered', subBuilder: OfferAnswered.create)
    ..aOM<VehicleAvailability>(43, _omitFieldNames ? '' : 'vehicleAvail', subBuilder: VehicleAvailability.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  EventBody clone() => EventBody()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  EventBody copyWith(void Function(EventBody) updates) => super.copyWith((message) => updates(message as EventBody)) as EventBody;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static EventBody create() => EventBody._();
  EventBody createEmptyInstance() => create();
  static $pb.PbList<EventBody> createRepeated() => $pb.PbList<EventBody>();
  @$core.pragma('dart2js:noInline')
  static EventBody getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<EventBody>(create);
  static EventBody? _defaultInstance;

  EventBody_Payload whichPayload() => _EventBody_PayloadByTag[$_whichOneof(0)]!;
  void clearPayload() => clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  $core.List<$core.int> get author => $_getN(0);
  @$pb.TagNumber(1)
  set author($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasAuthor() => $_has(0);
  @$pb.TagNumber(1)
  void clearAuthor() => clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get seq => $_getI64(1);
  @$pb.TagNumber(2)
  set seq($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearSeq() => clearField(2);

  @$pb.TagNumber(3)
  $fixnum.Int64 get hlc => $_getI64(2);
  @$pb.TagNumber(3)
  set hlc($fixnum.Int64 v) { $_setInt64(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasHlc() => $_has(2);
  @$pb.TagNumber(3)
  void clearHlc() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get ttlS => $_getIZ(3);
  @$pb.TagNumber(4)
  set ttlS($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasTtlS() => $_has(3);
  @$pb.TagNumber(4)
  void clearTtlS() => clearField(4);

  /// zakres MESH
  @$pb.TagNumber(10)
  KeyGrant get keyGrant => $_getN(4);
  @$pb.TagNumber(10)
  set keyGrant(KeyGrant v) { setField(10, v); }
  @$pb.TagNumber(10)
  $core.bool hasKeyGrant() => $_has(4);
  @$pb.TagNumber(10)
  void clearKeyGrant() => clearField(10);
  @$pb.TagNumber(10)
  KeyGrant ensureKeyGrant() => $_ensure(4);

  @$pb.TagNumber(11)
  KeyRevoked get keyRevoked => $_getN(5);
  @$pb.TagNumber(11)
  set keyRevoked(KeyRevoked v) { setField(11, v); }
  @$pb.TagNumber(11)
  $core.bool hasKeyRevoked() => $_has(5);
  @$pb.TagNumber(11)
  void clearKeyRevoked() => clearField(11);
  @$pb.TagNumber(11)
  KeyRevoked ensureKeyRevoked() => $_ensure(5);

  @$pb.TagNumber(12)
  SiteUpsert get siteUpsert => $_getN(6);
  @$pb.TagNumber(12)
  set siteUpsert(SiteUpsert v) { setField(12, v); }
  @$pb.TagNumber(12)
  $core.bool hasSiteUpsert() => $_has(6);
  @$pb.TagNumber(12)
  void clearSiteUpsert() => clearField(12);
  @$pb.TagNumber(12)
  SiteUpsert ensureSiteUpsert() => $_ensure(6);

  @$pb.TagNumber(13)
  SiteStatusSet get siteStatus => $_getN(7);
  @$pb.TagNumber(13)
  set siteStatus(SiteStatusSet v) { setField(13, v); }
  @$pb.TagNumber(13)
  $core.bool hasSiteStatus() => $_has(7);
  @$pb.TagNumber(13)
  void clearSiteStatus() => clearField(13);
  @$pb.TagNumber(13)
  SiteStatusSet ensureSiteStatus() => $_ensure(7);

  @$pb.TagNumber(14)
  NeedReported get need => $_getN(8);
  @$pb.TagNumber(14)
  set need(NeedReported v) { setField(14, v); }
  @$pb.TagNumber(14)
  $core.bool hasNeed() => $_has(8);
  @$pb.TagNumber(14)
  void clearNeed() => clearField(14);
  @$pb.TagNumber(14)
  NeedReported ensureNeed() => $_ensure(8);

  @$pb.TagNumber(15)
  OrderSet get order => $_getN(9);
  @$pb.TagNumber(15)
  set order(OrderSet v) { setField(15, v); }
  @$pb.TagNumber(15)
  $core.bool hasOrder() => $_has(9);
  @$pb.TagNumber(15)
  void clearOrder() => clearField(15);
  @$pb.TagNumber(15)
  OrderSet ensureOrder() => $_ensure(9);

  @$pb.TagNumber(17)
  Proposal get proposal => $_getN(10);
  @$pb.TagNumber(17)
  set proposal(Proposal v) { setField(17, v); }
  @$pb.TagNumber(17)
  $core.bool hasProposal() => $_has(10);
  @$pb.TagNumber(17)
  void clearProposal() => clearField(17);
  @$pb.TagNumber(17)
  Proposal ensureProposal() => $_ensure(10);

  @$pb.TagNumber(18)
  ProposalAnswer get proposalAnswer => $_getN(11);
  @$pb.TagNumber(18)
  set proposalAnswer(ProposalAnswer v) { setField(18, v); }
  @$pb.TagNumber(18)
  $core.bool hasProposalAnswer() => $_has(11);
  @$pb.TagNumber(18)
  void clearProposalAnswer() => clearField(18);
  @$pb.TagNumber(18)
  ProposalAnswer ensureProposalAnswer() => $_ensure(11);

  @$pb.TagNumber(19)
  OrderProgress get orderProgress => $_getN(12);
  @$pb.TagNumber(19)
  set orderProgress(OrderProgress v) { setField(19, v); }
  @$pb.TagNumber(19)
  $core.bool hasOrderProgress() => $_has(12);
  @$pb.TagNumber(19)
  void clearOrderProgress() => clearField(19);
  @$pb.TagNumber(19)
  OrderProgress ensureOrderProgress() => $_ensure(12);

  @$pb.TagNumber(20)
  DeliveryConfirmed get deliveryConfirmed => $_getN(13);
  @$pb.TagNumber(20)
  set deliveryConfirmed(DeliveryConfirmed v) { setField(20, v); }
  @$pb.TagNumber(20)
  $core.bool hasDeliveryConfirmed() => $_has(13);
  @$pb.TagNumber(20)
  void clearDeliveryConfirmed() => clearField(20);
  @$pb.TagNumber(20)
  DeliveryConfirmed ensureDeliveryConfirmed() => $_ensure(13);

  @$pb.TagNumber(21)
  ObstructionObs get obstruction => $_getN(14);
  @$pb.TagNumber(21)
  set obstruction(ObstructionObs v) { setField(21, v); }
  @$pb.TagNumber(21)
  $core.bool hasObstruction() => $_has(14);
  @$pb.TagNumber(21)
  void clearObstruction() => clearField(21);
  @$pb.TagNumber(21)
  ObstructionObs ensureObstruction() => $_ensure(14);

  @$pb.TagNumber(23)
  ChatMessage get chat => $_getN(15);
  @$pb.TagNumber(23)
  set chat(ChatMessage v) { setField(23, v); }
  @$pb.TagNumber(23)
  $core.bool hasChat() => $_has(15);
  @$pb.TagNumber(23)
  void clearChat() => clearField(23);
  @$pb.TagNumber(23)
  ChatMessage ensureChat() => $_ensure(15);

  @$pb.TagNumber(24)
  Announcement get announcement => $_getN(16);
  @$pb.TagNumber(24)
  set announcement(Announcement v) { setField(24, v); }
  @$pb.TagNumber(24)
  $core.bool hasAnnouncement() => $_has(16);
  @$pb.TagNumber(24)
  void clearAnnouncement() => clearField(24);
  @$pb.TagNumber(24)
  Announcement ensureAnnouncement() => $_ensure(16);

  @$pb.TagNumber(25)
  PositionBeacon get beacon => $_getN(17);
  @$pb.TagNumber(25)
  set beacon(PositionBeacon v) { setField(25, v); }
  @$pb.TagNumber(25)
  $core.bool hasBeacon() => $_has(17);
  @$pb.TagNumber(25)
  void clearBeacon() => clearField(25);
  @$pb.TagNumber(25)
  PositionBeacon ensureBeacon() => $_ensure(17);

  /// zakres BEZPOŚREDNI: tylko autor → serwer, nigdy przez mesh
  @$pb.TagNumber(40)
  StockSet get stockSet => $_getN(18);
  @$pb.TagNumber(40)
  set stockSet(StockSet v) { setField(40, v); }
  @$pb.TagNumber(40)
  $core.bool hasStockSet() => $_has(18);
  @$pb.TagNumber(40)
  void clearStockSet() => clearField(40);
  @$pb.TagNumber(40)
  StockSet ensureStockSet() => $_ensure(18);

  /// zakres SERWER: nigdy nie wychodzi poza serwer
  @$pb.TagNumber(41)
  OfferIssued get offerIssued => $_getN(19);
  @$pb.TagNumber(41)
  set offerIssued(OfferIssued v) { setField(41, v); }
  @$pb.TagNumber(41)
  $core.bool hasOfferIssued() => $_has(19);
  @$pb.TagNumber(41)
  void clearOfferIssued() => clearField(41);
  @$pb.TagNumber(41)
  OfferIssued ensureOfferIssued() => $_ensure(19);

  @$pb.TagNumber(42)
  OfferAnswered get offerAnswered => $_getN(20);
  @$pb.TagNumber(42)
  set offerAnswered(OfferAnswered v) { setField(42, v); }
  @$pb.TagNumber(42)
  $core.bool hasOfferAnswered() => $_has(20);
  @$pb.TagNumber(42)
  void clearOfferAnswered() => clearField(42);
  @$pb.TagNumber(42)
  OfferAnswered ensureOfferAnswered() => $_ensure(20);

  @$pb.TagNumber(43)
  VehicleAvailability get vehicleAvail => $_getN(21);
  @$pb.TagNumber(43)
  set vehicleAvail(VehicleAvailability v) { setField(43, v); }
  @$pb.TagNumber(43)
  $core.bool hasVehicleAvail() => $_has(21);
  @$pb.TagNumber(43)
  void clearVehicleAvail() => clearField(43);
  @$pb.TagNumber(43)
  VehicleAvailability ensureVehicleAvail() => $_ensure(21);
}

class KeyGrant extends $pb.GeneratedMessage {
  factory KeyGrant({
    $core.List<$core.int>? pubkey,
    Role? role,
    $core.int? subjectId,
    $core.String? name,
  }) {
    final $result = create();
    if (pubkey != null) {
      $result.pubkey = pubkey;
    }
    if (role != null) {
      $result.role = role;
    }
    if (subjectId != null) {
      $result.subjectId = subjectId;
    }
    if (name != null) {
      $result.name = name;
    }
    return $result;
  }
  KeyGrant._() : super();
  factory KeyGrant.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory KeyGrant.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'KeyGrant', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'pubkey', $pb.PbFieldType.OY)
    ..e<Role>(2, _omitFieldNames ? '' : 'role', $pb.PbFieldType.OE, defaultOrMaker: Role.ROLE_UNSPECIFIED, valueOf: Role.valueOf, enumValues: Role.values)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'subjectId', $pb.PbFieldType.OU3)
    ..aOS(4, _omitFieldNames ? '' : 'name')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  KeyGrant clone() => KeyGrant()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  KeyGrant copyWith(void Function(KeyGrant) updates) => super.copyWith((message) => updates(message as KeyGrant)) as KeyGrant;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static KeyGrant create() => KeyGrant._();
  KeyGrant createEmptyInstance() => create();
  static $pb.PbList<KeyGrant> createRepeated() => $pb.PbList<KeyGrant>();
  @$core.pragma('dart2js:noInline')
  static KeyGrant getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<KeyGrant>(create);
  static KeyGrant? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get pubkey => $_getN(0);
  @$pb.TagNumber(1)
  set pubkey($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasPubkey() => $_has(0);
  @$pb.TagNumber(1)
  void clearPubkey() => clearField(1);

  @$pb.TagNumber(2)
  Role get role => $_getN(1);
  @$pb.TagNumber(2)
  set role(Role v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasRole() => $_has(1);
  @$pb.TagNumber(2)
  void clearRole() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get subjectId => $_getIZ(2);
  @$pb.TagNumber(3)
  set subjectId($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasSubjectId() => $_has(2);
  @$pb.TagNumber(3)
  void clearSubjectId() => clearField(3);

  @$pb.TagNumber(4)
  $core.String get name => $_getSZ(3);
  @$pb.TagNumber(4)
  set name($core.String v) { $_setString(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasName() => $_has(3);
  @$pb.TagNumber(4)
  void clearName() => clearField(4);
}

class KeyRevoked extends $pb.GeneratedMessage {
  factory KeyRevoked({
    $core.List<$core.int>? author,
    $fixnum.Int64? lastValidSeq,
  }) {
    final $result = create();
    if (author != null) {
      $result.author = author;
    }
    if (lastValidSeq != null) {
      $result.lastValidSeq = lastValidSeq;
    }
    return $result;
  }
  KeyRevoked._() : super();
  factory KeyRevoked.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory KeyRevoked.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'KeyRevoked', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'author', $pb.PbFieldType.OY)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'lastValidSeq', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  KeyRevoked clone() => KeyRevoked()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  KeyRevoked copyWith(void Function(KeyRevoked) updates) => super.copyWith((message) => updates(message as KeyRevoked)) as KeyRevoked;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static KeyRevoked create() => KeyRevoked._();
  KeyRevoked createEmptyInstance() => create();
  static $pb.PbList<KeyRevoked> createRepeated() => $pb.PbList<KeyRevoked>();
  @$core.pragma('dart2js:noInline')
  static KeyRevoked getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<KeyRevoked>(create);
  static KeyRevoked? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get author => $_getN(0);
  @$pb.TagNumber(1)
  set author($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasAuthor() => $_has(0);
  @$pb.TagNumber(1)
  void clearAuthor() => clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get lastValidSeq => $_getI64(1);
  @$pb.TagNumber(2)
  set lastValidSeq($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasLastValidSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearLastValidSeq() => clearField(2);
}

class SiteUpsert extends $pb.GeneratedMessage {
  factory SiteUpsert({
    $core.int? siteId,
    SiteKind? kind,
    $core.String? name,
    $core.int? latE5,
    $core.int? lonE5,
    $core.String? contact,
  }) {
    final $result = create();
    if (siteId != null) {
      $result.siteId = siteId;
    }
    if (kind != null) {
      $result.kind = kind;
    }
    if (name != null) {
      $result.name = name;
    }
    if (latE5 != null) {
      $result.latE5 = latE5;
    }
    if (lonE5 != null) {
      $result.lonE5 = lonE5;
    }
    if (contact != null) {
      $result.contact = contact;
    }
    return $result;
  }
  SiteUpsert._() : super();
  factory SiteUpsert.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SiteUpsert.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SiteUpsert', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'siteId', $pb.PbFieldType.OU3)
    ..e<SiteKind>(2, _omitFieldNames ? '' : 'kind', $pb.PbFieldType.OE, defaultOrMaker: SiteKind.SITE_KIND_UNSPECIFIED, valueOf: SiteKind.valueOf, enumValues: SiteKind.values)
    ..aOS(3, _omitFieldNames ? '' : 'name')
    ..a<$core.int>(4, _omitFieldNames ? '' : 'latE5', $pb.PbFieldType.OS3)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'lonE5', $pb.PbFieldType.OS3)
    ..aOS(6, _omitFieldNames ? '' : 'contact')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SiteUpsert clone() => SiteUpsert()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SiteUpsert copyWith(void Function(SiteUpsert) updates) => super.copyWith((message) => updates(message as SiteUpsert)) as SiteUpsert;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SiteUpsert create() => SiteUpsert._();
  SiteUpsert createEmptyInstance() => create();
  static $pb.PbList<SiteUpsert> createRepeated() => $pb.PbList<SiteUpsert>();
  @$core.pragma('dart2js:noInline')
  static SiteUpsert getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SiteUpsert>(create);
  static SiteUpsert? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get siteId => $_getIZ(0);
  @$pb.TagNumber(1)
  set siteId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasSiteId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSiteId() => clearField(1);

  @$pb.TagNumber(2)
  SiteKind get kind => $_getN(1);
  @$pb.TagNumber(2)
  set kind(SiteKind v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearKind() => clearField(2);

  @$pb.TagNumber(3)
  $core.String get name => $_getSZ(2);
  @$pb.TagNumber(3)
  set name($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasName() => $_has(2);
  @$pb.TagNumber(3)
  void clearName() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get latE5 => $_getIZ(3);
  @$pb.TagNumber(4)
  set latE5($core.int v) { $_setSignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasLatE5() => $_has(3);
  @$pb.TagNumber(4)
  void clearLatE5() => clearField(4);

  @$pb.TagNumber(5)
  $core.int get lonE5 => $_getIZ(4);
  @$pb.TagNumber(5)
  set lonE5($core.int v) { $_setSignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasLonE5() => $_has(4);
  @$pb.TagNumber(5)
  void clearLonE5() => clearField(5);

  @$pb.TagNumber(6)
  $core.String get contact => $_getSZ(5);
  @$pb.TagNumber(6)
  set contact($core.String v) { $_setString(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasContact() => $_has(5);
  @$pb.TagNumber(6)
  void clearContact() => clearField(6);
}

class SiteStatusSet extends $pb.GeneratedMessage {
  factory SiteStatusSet({
    $core.int? siteId,
    Availability? avail,
    $core.Iterable<Product>? lacking,
    $core.String? note,
    $core.int? freePlaces,
  }) {
    final $result = create();
    if (siteId != null) {
      $result.siteId = siteId;
    }
    if (avail != null) {
      $result.avail = avail;
    }
    if (lacking != null) {
      $result.lacking.addAll(lacking);
    }
    if (note != null) {
      $result.note = note;
    }
    if (freePlaces != null) {
      $result.freePlaces = freePlaces;
    }
    return $result;
  }
  SiteStatusSet._() : super();
  factory SiteStatusSet.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SiteStatusSet.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SiteStatusSet', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'siteId', $pb.PbFieldType.OU3)
    ..e<Availability>(2, _omitFieldNames ? '' : 'avail', $pb.PbFieldType.OE, defaultOrMaker: Availability.AVAILABILITY_UNSPECIFIED, valueOf: Availability.valueOf, enumValues: Availability.values)
    ..pc<Product>(3, _omitFieldNames ? '' : 'lacking', $pb.PbFieldType.KE, valueOf: Product.valueOf, enumValues: Product.values, defaultEnumValue: Product.PRODUCT_UNSPECIFIED)
    ..aOS(4, _omitFieldNames ? '' : 'note')
    ..a<$core.int>(5, _omitFieldNames ? '' : 'freePlaces', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SiteStatusSet clone() => SiteStatusSet()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SiteStatusSet copyWith(void Function(SiteStatusSet) updates) => super.copyWith((message) => updates(message as SiteStatusSet)) as SiteStatusSet;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SiteStatusSet create() => SiteStatusSet._();
  SiteStatusSet createEmptyInstance() => create();
  static $pb.PbList<SiteStatusSet> createRepeated() => $pb.PbList<SiteStatusSet>();
  @$core.pragma('dart2js:noInline')
  static SiteStatusSet getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SiteStatusSet>(create);
  static SiteStatusSet? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get siteId => $_getIZ(0);
  @$pb.TagNumber(1)
  set siteId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasSiteId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSiteId() => clearField(1);

  @$pb.TagNumber(2)
  Availability get avail => $_getN(1);
  @$pb.TagNumber(2)
  set avail(Availability v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasAvail() => $_has(1);
  @$pb.TagNumber(2)
  void clearAvail() => clearField(2);

  @$pb.TagNumber(3)
  $core.List<Product> get lacking => $_getList(2);

  @$pb.TagNumber(4)
  $core.String get note => $_getSZ(3);
  @$pb.TagNumber(4)
  set note($core.String v) { $_setString(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasNote() => $_has(3);
  @$pb.TagNumber(4)
  void clearNote() => clearField(4);

  @$pb.TagNumber(5)
  $core.int get freePlaces => $_getIZ(4);
  @$pb.TagNumber(5)
  set freePlaces($core.int v) { $_setUnsignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasFreePlaces() => $_has(4);
  @$pb.TagNumber(5)
  void clearFreePlaces() => clearField(5);
}

class NeedReported extends $pb.GeneratedMessage {
  factory NeedReported({
    $core.int? siteId,
    Product? product,
    $core.int? qty,
    $core.int? lastsMin,
    $core.bool? lifeThreat,
    $core.int? ratePerH,
    $core.String? note,
    $fixnum.Int64? supersedesSeq,
  }) {
    final $result = create();
    if (siteId != null) {
      $result.siteId = siteId;
    }
    if (product != null) {
      $result.product = product;
    }
    if (qty != null) {
      $result.qty = qty;
    }
    if (lastsMin != null) {
      $result.lastsMin = lastsMin;
    }
    if (lifeThreat != null) {
      $result.lifeThreat = lifeThreat;
    }
    if (ratePerH != null) {
      $result.ratePerH = ratePerH;
    }
    if (note != null) {
      $result.note = note;
    }
    if (supersedesSeq != null) {
      $result.supersedesSeq = supersedesSeq;
    }
    return $result;
  }
  NeedReported._() : super();
  factory NeedReported.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory NeedReported.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'NeedReported', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'siteId', $pb.PbFieldType.OU3)
    ..e<Product>(2, _omitFieldNames ? '' : 'product', $pb.PbFieldType.OE, defaultOrMaker: Product.PRODUCT_UNSPECIFIED, valueOf: Product.valueOf, enumValues: Product.values)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'qty', $pb.PbFieldType.OU3)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'lastsMin', $pb.PbFieldType.OU3)
    ..aOB(5, _omitFieldNames ? '' : 'lifeThreat')
    ..a<$core.int>(6, _omitFieldNames ? '' : 'ratePerH', $pb.PbFieldType.OU3)
    ..aOS(7, _omitFieldNames ? '' : 'note')
    ..a<$fixnum.Int64>(8, _omitFieldNames ? '' : 'supersedesSeq', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  NeedReported clone() => NeedReported()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  NeedReported copyWith(void Function(NeedReported) updates) => super.copyWith((message) => updates(message as NeedReported)) as NeedReported;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static NeedReported create() => NeedReported._();
  NeedReported createEmptyInstance() => create();
  static $pb.PbList<NeedReported> createRepeated() => $pb.PbList<NeedReported>();
  @$core.pragma('dart2js:noInline')
  static NeedReported getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<NeedReported>(create);
  static NeedReported? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get siteId => $_getIZ(0);
  @$pb.TagNumber(1)
  set siteId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasSiteId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSiteId() => clearField(1);

  @$pb.TagNumber(2)
  Product get product => $_getN(1);
  @$pb.TagNumber(2)
  set product(Product v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasProduct() => $_has(1);
  @$pb.TagNumber(2)
  void clearProduct() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get qty => $_getIZ(2);
  @$pb.TagNumber(3)
  set qty($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasQty() => $_has(2);
  @$pb.TagNumber(3)
  void clearQty() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get lastsMin => $_getIZ(3);
  @$pb.TagNumber(4)
  set lastsMin($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasLastsMin() => $_has(3);
  @$pb.TagNumber(4)
  void clearLastsMin() => clearField(4);

  @$pb.TagNumber(5)
  $core.bool get lifeThreat => $_getBF(4);
  @$pb.TagNumber(5)
  set lifeThreat($core.bool v) { $_setBool(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasLifeThreat() => $_has(4);
  @$pb.TagNumber(5)
  void clearLifeThreat() => clearField(5);

  @$pb.TagNumber(6)
  $core.int get ratePerH => $_getIZ(5);
  @$pb.TagNumber(6)
  set ratePerH($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasRatePerH() => $_has(5);
  @$pb.TagNumber(6)
  void clearRatePerH() => clearField(6);

  @$pb.TagNumber(7)
  $core.String get note => $_getSZ(6);
  @$pb.TagNumber(7)
  set note($core.String v) { $_setString(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasNote() => $_has(6);
  @$pb.TagNumber(7)
  void clearNote() => clearField(7);

  @$pb.TagNumber(8)
  $fixnum.Int64 get supersedesSeq => $_getI64(7);
  @$pb.TagNumber(8)
  set supersedesSeq($fixnum.Int64 v) { $_setInt64(7, v); }
  @$pb.TagNumber(8)
  $core.bool hasSupersedesSeq() => $_has(7);
  @$pb.TagNumber(8)
  void clearSupersedesSeq() => clearField(8);
}

class OrderSet extends $pb.GeneratedMessage {
  factory OrderSet({
    $core.int? orderId,
    $core.int? version,
    OrderStatus? status,
    $core.List<$core.int>? needAuthor,
    $fixnum.Int64? needSeq,
    Product? product,
    $core.int? qty,
    $core.int? fromSite,
    $core.int? toSite,
    $fixnum.Int64? deadlineS,
    $core.bool? critical,
  }) {
    final $result = create();
    if (orderId != null) {
      $result.orderId = orderId;
    }
    if (version != null) {
      $result.version = version;
    }
    if (status != null) {
      $result.status = status;
    }
    if (needAuthor != null) {
      $result.needAuthor = needAuthor;
    }
    if (needSeq != null) {
      $result.needSeq = needSeq;
    }
    if (product != null) {
      $result.product = product;
    }
    if (qty != null) {
      $result.qty = qty;
    }
    if (fromSite != null) {
      $result.fromSite = fromSite;
    }
    if (toSite != null) {
      $result.toSite = toSite;
    }
    if (deadlineS != null) {
      $result.deadlineS = deadlineS;
    }
    if (critical != null) {
      $result.critical = critical;
    }
    return $result;
  }
  OrderSet._() : super();
  factory OrderSet.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory OrderSet.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'OrderSet', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'orderId', $pb.PbFieldType.OU3)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'version', $pb.PbFieldType.OU3)
    ..e<OrderStatus>(3, _omitFieldNames ? '' : 'status', $pb.PbFieldType.OE, defaultOrMaker: OrderStatus.ORDER_STATUS_UNSPECIFIED, valueOf: OrderStatus.valueOf, enumValues: OrderStatus.values)
    ..a<$core.List<$core.int>>(4, _omitFieldNames ? '' : 'needAuthor', $pb.PbFieldType.OY)
    ..a<$fixnum.Int64>(5, _omitFieldNames ? '' : 'needSeq', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..e<Product>(6, _omitFieldNames ? '' : 'product', $pb.PbFieldType.OE, defaultOrMaker: Product.PRODUCT_UNSPECIFIED, valueOf: Product.valueOf, enumValues: Product.values)
    ..a<$core.int>(7, _omitFieldNames ? '' : 'qty', $pb.PbFieldType.OU3)
    ..a<$core.int>(8, _omitFieldNames ? '' : 'fromSite', $pb.PbFieldType.OU3)
    ..a<$core.int>(9, _omitFieldNames ? '' : 'toSite', $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(10, _omitFieldNames ? '' : 'deadlineS', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..aOB(11, _omitFieldNames ? '' : 'critical')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  OrderSet clone() => OrderSet()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  OrderSet copyWith(void Function(OrderSet) updates) => super.copyWith((message) => updates(message as OrderSet)) as OrderSet;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static OrderSet create() => OrderSet._();
  OrderSet createEmptyInstance() => create();
  static $pb.PbList<OrderSet> createRepeated() => $pb.PbList<OrderSet>();
  @$core.pragma('dart2js:noInline')
  static OrderSet getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<OrderSet>(create);
  static OrderSet? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get orderId => $_getIZ(0);
  @$pb.TagNumber(1)
  set orderId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasOrderId() => $_has(0);
  @$pb.TagNumber(1)
  void clearOrderId() => clearField(1);

  @$pb.TagNumber(2)
  $core.int get version => $_getIZ(1);
  @$pb.TagNumber(2)
  set version($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasVersion() => $_has(1);
  @$pb.TagNumber(2)
  void clearVersion() => clearField(2);

  @$pb.TagNumber(3)
  OrderStatus get status => $_getN(2);
  @$pb.TagNumber(3)
  set status(OrderStatus v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasStatus() => $_has(2);
  @$pb.TagNumber(3)
  void clearStatus() => clearField(3);

  @$pb.TagNumber(4)
  $core.List<$core.int> get needAuthor => $_getN(3);
  @$pb.TagNumber(4)
  set needAuthor($core.List<$core.int> v) { $_setBytes(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasNeedAuthor() => $_has(3);
  @$pb.TagNumber(4)
  void clearNeedAuthor() => clearField(4);

  @$pb.TagNumber(5)
  $fixnum.Int64 get needSeq => $_getI64(4);
  @$pb.TagNumber(5)
  set needSeq($fixnum.Int64 v) { $_setInt64(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasNeedSeq() => $_has(4);
  @$pb.TagNumber(5)
  void clearNeedSeq() => clearField(5);

  @$pb.TagNumber(6)
  Product get product => $_getN(5);
  @$pb.TagNumber(6)
  set product(Product v) { setField(6, v); }
  @$pb.TagNumber(6)
  $core.bool hasProduct() => $_has(5);
  @$pb.TagNumber(6)
  void clearProduct() => clearField(6);

  @$pb.TagNumber(7)
  $core.int get qty => $_getIZ(6);
  @$pb.TagNumber(7)
  set qty($core.int v) { $_setUnsignedInt32(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasQty() => $_has(6);
  @$pb.TagNumber(7)
  void clearQty() => clearField(7);

  @$pb.TagNumber(8)
  $core.int get fromSite => $_getIZ(7);
  @$pb.TagNumber(8)
  set fromSite($core.int v) { $_setUnsignedInt32(7, v); }
  @$pb.TagNumber(8)
  $core.bool hasFromSite() => $_has(7);
  @$pb.TagNumber(8)
  void clearFromSite() => clearField(8);

  @$pb.TagNumber(9)
  $core.int get toSite => $_getIZ(8);
  @$pb.TagNumber(9)
  set toSite($core.int v) { $_setUnsignedInt32(8, v); }
  @$pb.TagNumber(9)
  $core.bool hasToSite() => $_has(8);
  @$pb.TagNumber(9)
  void clearToSite() => clearField(9);

  @$pb.TagNumber(10)
  $fixnum.Int64 get deadlineS => $_getI64(9);
  @$pb.TagNumber(10)
  set deadlineS($fixnum.Int64 v) { $_setInt64(9, v); }
  @$pb.TagNumber(10)
  $core.bool hasDeadlineS() => $_has(9);
  @$pb.TagNumber(10)
  void clearDeadlineS() => clearField(10);

  @$pb.TagNumber(11)
  $core.bool get critical => $_getBF(10);
  @$pb.TagNumber(11)
  set critical($core.bool v) { $_setBool(10, v); }
  @$pb.TagNumber(11)
  $core.bool hasCritical() => $_has(10);
  @$pb.TagNumber(11)
  void clearCritical() => clearField(11);
}

/// Wyjaśnienie jako kody: zdanie składa urządzenie z lokalnych szablonów.
class Why extends $pb.GeneratedMessage {
  factory Why({
    WhyCode? code,
    $core.int? altVehicleId,
    $core.int? deltaMin,
    $core.int? freeUnits,
    $core.int? refusedCarrierId,
    $core.int? sourceSite,
    $core.bool? farSource,
    $core.bool? critical,
  }) {
    final $result = create();
    if (code != null) {
      $result.code = code;
    }
    if (altVehicleId != null) {
      $result.altVehicleId = altVehicleId;
    }
    if (deltaMin != null) {
      $result.deltaMin = deltaMin;
    }
    if (freeUnits != null) {
      $result.freeUnits = freeUnits;
    }
    if (refusedCarrierId != null) {
      $result.refusedCarrierId = refusedCarrierId;
    }
    if (sourceSite != null) {
      $result.sourceSite = sourceSite;
    }
    if (farSource != null) {
      $result.farSource = farSource;
    }
    if (critical != null) {
      $result.critical = critical;
    }
    return $result;
  }
  Why._() : super();
  factory Why.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Why.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Why', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..e<WhyCode>(1, _omitFieldNames ? '' : 'code', $pb.PbFieldType.OE, defaultOrMaker: WhyCode.WHY_UNSPECIFIED, valueOf: WhyCode.valueOf, enumValues: WhyCode.values)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'altVehicleId', $pb.PbFieldType.OU3)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'deltaMin', $pb.PbFieldType.OU3)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'freeUnits', $pb.PbFieldType.OU3)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'refusedCarrierId', $pb.PbFieldType.OU3)
    ..a<$core.int>(6, _omitFieldNames ? '' : 'sourceSite', $pb.PbFieldType.OU3)
    ..aOB(7, _omitFieldNames ? '' : 'farSource')
    ..aOB(8, _omitFieldNames ? '' : 'critical')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Why clone() => Why()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Why copyWith(void Function(Why) updates) => super.copyWith((message) => updates(message as Why)) as Why;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Why create() => Why._();
  Why createEmptyInstance() => create();
  static $pb.PbList<Why> createRepeated() => $pb.PbList<Why>();
  @$core.pragma('dart2js:noInline')
  static Why getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Why>(create);
  static Why? _defaultInstance;

  @$pb.TagNumber(1)
  WhyCode get code => $_getN(0);
  @$pb.TagNumber(1)
  set code(WhyCode v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasCode() => $_has(0);
  @$pb.TagNumber(1)
  void clearCode() => clearField(1);

  @$pb.TagNumber(2)
  $core.int get altVehicleId => $_getIZ(1);
  @$pb.TagNumber(2)
  set altVehicleId($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasAltVehicleId() => $_has(1);
  @$pb.TagNumber(2)
  void clearAltVehicleId() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get deltaMin => $_getIZ(2);
  @$pb.TagNumber(3)
  set deltaMin($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasDeltaMin() => $_has(2);
  @$pb.TagNumber(3)
  void clearDeltaMin() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get freeUnits => $_getIZ(3);
  @$pb.TagNumber(4)
  set freeUnits($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasFreeUnits() => $_has(3);
  @$pb.TagNumber(4)
  void clearFreeUnits() => clearField(4);

  @$pb.TagNumber(5)
  $core.int get refusedCarrierId => $_getIZ(4);
  @$pb.TagNumber(5)
  set refusedCarrierId($core.int v) { $_setUnsignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasRefusedCarrierId() => $_has(4);
  @$pb.TagNumber(5)
  void clearRefusedCarrierId() => clearField(5);

  @$pb.TagNumber(6)
  $core.int get sourceSite => $_getIZ(5);
  @$pb.TagNumber(6)
  set sourceSite($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasSourceSite() => $_has(5);
  @$pb.TagNumber(6)
  void clearSourceSite() => clearField(6);

  @$pb.TagNumber(7)
  $core.bool get farSource => $_getBF(6);
  @$pb.TagNumber(7)
  set farSource($core.bool v) { $_setBool(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasFarSource() => $_has(6);
  @$pb.TagNumber(7)
  void clearFarSource() => clearField(7);

  @$pb.TagNumber(8)
  $core.bool get critical => $_getBF(7);
  @$pb.TagNumber(8)
  set critical($core.bool v) { $_setBool(7, v); }
  @$pb.TagNumber(8)
  $core.bool hasCritical() => $_has(7);
  @$pb.TagNumber(8)
  void clearCritical() => clearField(8);
}

class Proposal extends $pb.GeneratedMessage {
  factory Proposal({
    $core.int? proposalId,
    ProposalKind? kind,
    $core.int? orderId,
    $core.int? vehicleId,
    $core.int? position,
    Why? why,
  }) {
    final $result = create();
    if (proposalId != null) {
      $result.proposalId = proposalId;
    }
    if (kind != null) {
      $result.kind = kind;
    }
    if (orderId != null) {
      $result.orderId = orderId;
    }
    if (vehicleId != null) {
      $result.vehicleId = vehicleId;
    }
    if (position != null) {
      $result.position = position;
    }
    if (why != null) {
      $result.why = why;
    }
    return $result;
  }
  Proposal._() : super();
  factory Proposal.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Proposal.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Proposal', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'proposalId', $pb.PbFieldType.OU3)
    ..e<ProposalKind>(2, _omitFieldNames ? '' : 'kind', $pb.PbFieldType.OE, defaultOrMaker: ProposalKind.PROPOSAL_KIND_UNSPECIFIED, valueOf: ProposalKind.valueOf, enumValues: ProposalKind.values)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'orderId', $pb.PbFieldType.OU3)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'vehicleId', $pb.PbFieldType.OU3)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'position', $pb.PbFieldType.OU3)
    ..aOM<Why>(6, _omitFieldNames ? '' : 'why', subBuilder: Why.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Proposal clone() => Proposal()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Proposal copyWith(void Function(Proposal) updates) => super.copyWith((message) => updates(message as Proposal)) as Proposal;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Proposal create() => Proposal._();
  Proposal createEmptyInstance() => create();
  static $pb.PbList<Proposal> createRepeated() => $pb.PbList<Proposal>();
  @$core.pragma('dart2js:noInline')
  static Proposal getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Proposal>(create);
  static Proposal? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get proposalId => $_getIZ(0);
  @$pb.TagNumber(1)
  set proposalId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasProposalId() => $_has(0);
  @$pb.TagNumber(1)
  void clearProposalId() => clearField(1);

  @$pb.TagNumber(2)
  ProposalKind get kind => $_getN(1);
  @$pb.TagNumber(2)
  set kind(ProposalKind v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearKind() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get orderId => $_getIZ(2);
  @$pb.TagNumber(3)
  set orderId($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasOrderId() => $_has(2);
  @$pb.TagNumber(3)
  void clearOrderId() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get vehicleId => $_getIZ(3);
  @$pb.TagNumber(4)
  set vehicleId($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasVehicleId() => $_has(3);
  @$pb.TagNumber(4)
  void clearVehicleId() => clearField(4);

  @$pb.TagNumber(5)
  $core.int get position => $_getIZ(4);
  @$pb.TagNumber(5)
  set position($core.int v) { $_setUnsignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasPosition() => $_has(4);
  @$pb.TagNumber(5)
  void clearPosition() => clearField(5);

  @$pb.TagNumber(6)
  Why get why => $_getN(5);
  @$pb.TagNumber(6)
  set why(Why v) { setField(6, v); }
  @$pb.TagNumber(6)
  $core.bool hasWhy() => $_has(5);
  @$pb.TagNumber(6)
  void clearWhy() => clearField(6);
  @$pb.TagNumber(6)
  Why ensureWhy() => $_ensure(5);
}

class ProposalAnswer extends $pb.GeneratedMessage {
  factory ProposalAnswer({
    $core.int? proposalId,
    $core.bool? accept,
  }) {
    final $result = create();
    if (proposalId != null) {
      $result.proposalId = proposalId;
    }
    if (accept != null) {
      $result.accept = accept;
    }
    return $result;
  }
  ProposalAnswer._() : super();
  factory ProposalAnswer.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ProposalAnswer.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ProposalAnswer', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'proposalId', $pb.PbFieldType.OU3)
    ..aOB(2, _omitFieldNames ? '' : 'accept')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ProposalAnswer clone() => ProposalAnswer()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ProposalAnswer copyWith(void Function(ProposalAnswer) updates) => super.copyWith((message) => updates(message as ProposalAnswer)) as ProposalAnswer;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ProposalAnswer create() => ProposalAnswer._();
  ProposalAnswer createEmptyInstance() => create();
  static $pb.PbList<ProposalAnswer> createRepeated() => $pb.PbList<ProposalAnswer>();
  @$core.pragma('dart2js:noInline')
  static ProposalAnswer getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ProposalAnswer>(create);
  static ProposalAnswer? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get proposalId => $_getIZ(0);
  @$pb.TagNumber(1)
  set proposalId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasProposalId() => $_has(0);
  @$pb.TagNumber(1)
  void clearProposalId() => clearField(1);

  @$pb.TagNumber(2)
  $core.bool get accept => $_getBF(1);
  @$pb.TagNumber(2)
  set accept($core.bool v) { $_setBool(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasAccept() => $_has(1);
  @$pb.TagNumber(2)
  void clearAccept() => clearField(2);
}

class OrderProgress extends $pb.GeneratedMessage {
  factory OrderProgress({
    $core.int? orderId,
    Stage? stage,
  }) {
    final $result = create();
    if (orderId != null) {
      $result.orderId = orderId;
    }
    if (stage != null) {
      $result.stage = stage;
    }
    return $result;
  }
  OrderProgress._() : super();
  factory OrderProgress.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory OrderProgress.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'OrderProgress', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'orderId', $pb.PbFieldType.OU3)
    ..e<Stage>(2, _omitFieldNames ? '' : 'stage', $pb.PbFieldType.OE, defaultOrMaker: Stage.STAGE_UNSPECIFIED, valueOf: Stage.valueOf, enumValues: Stage.values)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  OrderProgress clone() => OrderProgress()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  OrderProgress copyWith(void Function(OrderProgress) updates) => super.copyWith((message) => updates(message as OrderProgress)) as OrderProgress;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static OrderProgress create() => OrderProgress._();
  OrderProgress createEmptyInstance() => create();
  static $pb.PbList<OrderProgress> createRepeated() => $pb.PbList<OrderProgress>();
  @$core.pragma('dart2js:noInline')
  static OrderProgress getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<OrderProgress>(create);
  static OrderProgress? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get orderId => $_getIZ(0);
  @$pb.TagNumber(1)
  set orderId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasOrderId() => $_has(0);
  @$pb.TagNumber(1)
  void clearOrderId() => clearField(1);

  @$pb.TagNumber(2)
  Stage get stage => $_getN(1);
  @$pb.TagNumber(2)
  set stage(Stage v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasStage() => $_has(1);
  @$pb.TagNumber(2)
  void clearStage() => clearField(2);
}

class DeliveryConfirmed extends $pb.GeneratedMessage {
  factory DeliveryConfirmed({
    $core.int? orderId,
    $core.int? qtyReceived,
    $core.int? lastsMin,
  }) {
    final $result = create();
    if (orderId != null) {
      $result.orderId = orderId;
    }
    if (qtyReceived != null) {
      $result.qtyReceived = qtyReceived;
    }
    if (lastsMin != null) {
      $result.lastsMin = lastsMin;
    }
    return $result;
  }
  DeliveryConfirmed._() : super();
  factory DeliveryConfirmed.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory DeliveryConfirmed.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'DeliveryConfirmed', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'orderId', $pb.PbFieldType.OU3)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'qtyReceived', $pb.PbFieldType.OU3)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'lastsMin', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  DeliveryConfirmed clone() => DeliveryConfirmed()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  DeliveryConfirmed copyWith(void Function(DeliveryConfirmed) updates) => super.copyWith((message) => updates(message as DeliveryConfirmed)) as DeliveryConfirmed;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static DeliveryConfirmed create() => DeliveryConfirmed._();
  DeliveryConfirmed createEmptyInstance() => create();
  static $pb.PbList<DeliveryConfirmed> createRepeated() => $pb.PbList<DeliveryConfirmed>();
  @$core.pragma('dart2js:noInline')
  static DeliveryConfirmed getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<DeliveryConfirmed>(create);
  static DeliveryConfirmed? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get orderId => $_getIZ(0);
  @$pb.TagNumber(1)
  set orderId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasOrderId() => $_has(0);
  @$pb.TagNumber(1)
  void clearOrderId() => clearField(1);

  @$pb.TagNumber(2)
  $core.int get qtyReceived => $_getIZ(1);
  @$pb.TagNumber(2)
  set qtyReceived($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasQtyReceived() => $_has(1);
  @$pb.TagNumber(2)
  void clearQtyReceived() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get lastsMin => $_getIZ(2);
  @$pb.TagNumber(3)
  set lastsMin($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasLastsMin() => $_has(2);
  @$pb.TagNumber(3)
  void clearLastsMin() => clearField(3);
}

class ObstructionObs extends $pb.GeneratedMessage {
  factory ObstructionObs({
    $core.int? edgeId,
    ObstructionKind? kind,
    $core.bool? passable,
    $core.int? latE5,
    $core.int? lonE5,
  }) {
    final $result = create();
    if (edgeId != null) {
      $result.edgeId = edgeId;
    }
    if (kind != null) {
      $result.kind = kind;
    }
    if (passable != null) {
      $result.passable = passable;
    }
    if (latE5 != null) {
      $result.latE5 = latE5;
    }
    if (lonE5 != null) {
      $result.lonE5 = lonE5;
    }
    return $result;
  }
  ObstructionObs._() : super();
  factory ObstructionObs.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ObstructionObs.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ObstructionObs', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'edgeId', $pb.PbFieldType.OU3)
    ..e<ObstructionKind>(2, _omitFieldNames ? '' : 'kind', $pb.PbFieldType.OE, defaultOrMaker: ObstructionKind.OBSTRUCTION_KIND_UNSPECIFIED, valueOf: ObstructionKind.valueOf, enumValues: ObstructionKind.values)
    ..aOB(3, _omitFieldNames ? '' : 'passable')
    ..a<$core.int>(4, _omitFieldNames ? '' : 'latE5', $pb.PbFieldType.OS3)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'lonE5', $pb.PbFieldType.OS3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ObstructionObs clone() => ObstructionObs()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ObstructionObs copyWith(void Function(ObstructionObs) updates) => super.copyWith((message) => updates(message as ObstructionObs)) as ObstructionObs;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ObstructionObs create() => ObstructionObs._();
  ObstructionObs createEmptyInstance() => create();
  static $pb.PbList<ObstructionObs> createRepeated() => $pb.PbList<ObstructionObs>();
  @$core.pragma('dart2js:noInline')
  static ObstructionObs getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ObstructionObs>(create);
  static ObstructionObs? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get edgeId => $_getIZ(0);
  @$pb.TagNumber(1)
  set edgeId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasEdgeId() => $_has(0);
  @$pb.TagNumber(1)
  void clearEdgeId() => clearField(1);

  @$pb.TagNumber(2)
  ObstructionKind get kind => $_getN(1);
  @$pb.TagNumber(2)
  set kind(ObstructionKind v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasKind() => $_has(1);
  @$pb.TagNumber(2)
  void clearKind() => clearField(2);

  @$pb.TagNumber(3)
  $core.bool get passable => $_getBF(2);
  @$pb.TagNumber(3)
  set passable($core.bool v) { $_setBool(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasPassable() => $_has(2);
  @$pb.TagNumber(3)
  void clearPassable() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get latE5 => $_getIZ(3);
  @$pb.TagNumber(4)
  set latE5($core.int v) { $_setSignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasLatE5() => $_has(3);
  @$pb.TagNumber(4)
  void clearLatE5() => clearField(4);

  @$pb.TagNumber(5)
  $core.int get lonE5 => $_getIZ(4);
  @$pb.TagNumber(5)
  set lonE5($core.int v) { $_setSignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasLonE5() => $_has(4);
  @$pb.TagNumber(5)
  void clearLonE5() => clearField(5);
}

class ChatMessage extends $pb.GeneratedMessage {
  factory ChatMessage({
    $core.List<$core.int>? to,
    $core.String? text,
  }) {
    final $result = create();
    if (to != null) {
      $result.to = to;
    }
    if (text != null) {
      $result.text = text;
    }
    return $result;
  }
  ChatMessage._() : super();
  factory ChatMessage.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory ChatMessage.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'ChatMessage', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'to', $pb.PbFieldType.OY)
    ..aOS(2, _omitFieldNames ? '' : 'text')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  ChatMessage clone() => ChatMessage()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  ChatMessage copyWith(void Function(ChatMessage) updates) => super.copyWith((message) => updates(message as ChatMessage)) as ChatMessage;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static ChatMessage create() => ChatMessage._();
  ChatMessage createEmptyInstance() => create();
  static $pb.PbList<ChatMessage> createRepeated() => $pb.PbList<ChatMessage>();
  @$core.pragma('dart2js:noInline')
  static ChatMessage getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<ChatMessage>(create);
  static ChatMessage? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get to => $_getN(0);
  @$pb.TagNumber(1)
  set to($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasTo() => $_has(0);
  @$pb.TagNumber(1)
  void clearTo() => clearField(1);

  @$pb.TagNumber(2)
  $core.String get text => $_getSZ(1);
  @$pb.TagNumber(2)
  set text($core.String v) { $_setString(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasText() => $_has(1);
  @$pb.TagNumber(2)
  void clearText() => clearField(2);
}

class Announcement extends $pb.GeneratedMessage {
  factory Announcement({
    $core.String? text,
    $core.bool? alarm,
  }) {
    final $result = create();
    if (text != null) {
      $result.text = text;
    }
    if (alarm != null) {
      $result.alarm = alarm;
    }
    return $result;
  }
  Announcement._() : super();
  factory Announcement.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Announcement.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Announcement', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..aOS(1, _omitFieldNames ? '' : 'text')
    ..aOB(2, _omitFieldNames ? '' : 'alarm')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Announcement clone() => Announcement()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Announcement copyWith(void Function(Announcement) updates) => super.copyWith((message) => updates(message as Announcement)) as Announcement;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Announcement create() => Announcement._();
  Announcement createEmptyInstance() => create();
  static $pb.PbList<Announcement> createRepeated() => $pb.PbList<Announcement>();
  @$core.pragma('dart2js:noInline')
  static Announcement getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Announcement>(create);
  static Announcement? _defaultInstance;

  @$pb.TagNumber(1)
  $core.String get text => $_getSZ(0);
  @$pb.TagNumber(1)
  set text($core.String v) { $_setString(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasText() => $_has(0);
  @$pb.TagNumber(1)
  void clearText() => clearField(1);

  @$pb.TagNumber(2)
  $core.bool get alarm => $_getBF(1);
  @$pb.TagNumber(2)
  set alarm($core.bool v) { $_setBool(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasAlarm() => $_has(1);
  @$pb.TagNumber(2)
  void clearAlarm() => clearField(2);
}

class PositionBeacon extends $pb.GeneratedMessage {
  factory PositionBeacon({
    $core.int? vehicleId,
    $core.int? latE5,
    $core.int? lonE5,
    $core.int? batteryPct,
  }) {
    final $result = create();
    if (vehicleId != null) {
      $result.vehicleId = vehicleId;
    }
    if (latE5 != null) {
      $result.latE5 = latE5;
    }
    if (lonE5 != null) {
      $result.lonE5 = lonE5;
    }
    if (batteryPct != null) {
      $result.batteryPct = batteryPct;
    }
    return $result;
  }
  PositionBeacon._() : super();
  factory PositionBeacon.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory PositionBeacon.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'PositionBeacon', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'vehicleId', $pb.PbFieldType.OU3)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'latE5', $pb.PbFieldType.OS3)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'lonE5', $pb.PbFieldType.OS3)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'batteryPct', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  PositionBeacon clone() => PositionBeacon()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  PositionBeacon copyWith(void Function(PositionBeacon) updates) => super.copyWith((message) => updates(message as PositionBeacon)) as PositionBeacon;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static PositionBeacon create() => PositionBeacon._();
  PositionBeacon createEmptyInstance() => create();
  static $pb.PbList<PositionBeacon> createRepeated() => $pb.PbList<PositionBeacon>();
  @$core.pragma('dart2js:noInline')
  static PositionBeacon getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<PositionBeacon>(create);
  static PositionBeacon? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get vehicleId => $_getIZ(0);
  @$pb.TagNumber(1)
  set vehicleId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasVehicleId() => $_has(0);
  @$pb.TagNumber(1)
  void clearVehicleId() => clearField(1);

  @$pb.TagNumber(2)
  $core.int get latE5 => $_getIZ(1);
  @$pb.TagNumber(2)
  set latE5($core.int v) { $_setSignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasLatE5() => $_has(1);
  @$pb.TagNumber(2)
  void clearLatE5() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get lonE5 => $_getIZ(2);
  @$pb.TagNumber(3)
  set lonE5($core.int v) { $_setSignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasLonE5() => $_has(2);
  @$pb.TagNumber(3)
  void clearLonE5() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get batteryPct => $_getIZ(3);
  @$pb.TagNumber(4)
  set batteryPct($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasBatteryPct() => $_has(3);
  @$pb.TagNumber(4)
  void clearBatteryPct() => clearField(4);
}

class StockSet extends $pb.GeneratedMessage {
  factory StockSet({
    $core.int? siteId,
    Product? product,
    $core.int? qty,
  }) {
    final $result = create();
    if (siteId != null) {
      $result.siteId = siteId;
    }
    if (product != null) {
      $result.product = product;
    }
    if (qty != null) {
      $result.qty = qty;
    }
    return $result;
  }
  StockSet._() : super();
  factory StockSet.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory StockSet.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'StockSet', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'siteId', $pb.PbFieldType.OU3)
    ..e<Product>(2, _omitFieldNames ? '' : 'product', $pb.PbFieldType.OE, defaultOrMaker: Product.PRODUCT_UNSPECIFIED, valueOf: Product.valueOf, enumValues: Product.values)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'qty', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  StockSet clone() => StockSet()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  StockSet copyWith(void Function(StockSet) updates) => super.copyWith((message) => updates(message as StockSet)) as StockSet;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static StockSet create() => StockSet._();
  StockSet createEmptyInstance() => create();
  static $pb.PbList<StockSet> createRepeated() => $pb.PbList<StockSet>();
  @$core.pragma('dart2js:noInline')
  static StockSet getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<StockSet>(create);
  static StockSet? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get siteId => $_getIZ(0);
  @$pb.TagNumber(1)
  set siteId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasSiteId() => $_has(0);
  @$pb.TagNumber(1)
  void clearSiteId() => clearField(1);

  @$pb.TagNumber(2)
  Product get product => $_getN(1);
  @$pb.TagNumber(2)
  set product(Product v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasProduct() => $_has(1);
  @$pb.TagNumber(2)
  void clearProduct() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get qty => $_getIZ(2);
  @$pb.TagNumber(3)
  set qty($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasQty() => $_has(2);
  @$pb.TagNumber(3)
  void clearQty() => clearField(3);
}

class OfferIssued extends $pb.GeneratedMessage {
  factory OfferIssued({
    $core.int? offerId,
    $core.int? orderId,
    $core.int? carrierId,
    $core.int? vehicleId,
    $core.int? fromSite,
    $core.int? timeoutS,
  }) {
    final $result = create();
    if (offerId != null) {
      $result.offerId = offerId;
    }
    if (orderId != null) {
      $result.orderId = orderId;
    }
    if (carrierId != null) {
      $result.carrierId = carrierId;
    }
    if (vehicleId != null) {
      $result.vehicleId = vehicleId;
    }
    if (fromSite != null) {
      $result.fromSite = fromSite;
    }
    if (timeoutS != null) {
      $result.timeoutS = timeoutS;
    }
    return $result;
  }
  OfferIssued._() : super();
  factory OfferIssued.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory OfferIssued.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'OfferIssued', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'offerId', $pb.PbFieldType.OU3)
    ..a<$core.int>(2, _omitFieldNames ? '' : 'orderId', $pb.PbFieldType.OU3)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'carrierId', $pb.PbFieldType.OU3)
    ..a<$core.int>(4, _omitFieldNames ? '' : 'vehicleId', $pb.PbFieldType.OU3)
    ..a<$core.int>(5, _omitFieldNames ? '' : 'fromSite', $pb.PbFieldType.OU3)
    ..a<$core.int>(6, _omitFieldNames ? '' : 'timeoutS', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  OfferIssued clone() => OfferIssued()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  OfferIssued copyWith(void Function(OfferIssued) updates) => super.copyWith((message) => updates(message as OfferIssued)) as OfferIssued;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static OfferIssued create() => OfferIssued._();
  OfferIssued createEmptyInstance() => create();
  static $pb.PbList<OfferIssued> createRepeated() => $pb.PbList<OfferIssued>();
  @$core.pragma('dart2js:noInline')
  static OfferIssued getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<OfferIssued>(create);
  static OfferIssued? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get offerId => $_getIZ(0);
  @$pb.TagNumber(1)
  set offerId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasOfferId() => $_has(0);
  @$pb.TagNumber(1)
  void clearOfferId() => clearField(1);

  @$pb.TagNumber(2)
  $core.int get orderId => $_getIZ(1);
  @$pb.TagNumber(2)
  set orderId($core.int v) { $_setUnsignedInt32(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasOrderId() => $_has(1);
  @$pb.TagNumber(2)
  void clearOrderId() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get carrierId => $_getIZ(2);
  @$pb.TagNumber(3)
  set carrierId($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasCarrierId() => $_has(2);
  @$pb.TagNumber(3)
  void clearCarrierId() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get vehicleId => $_getIZ(3);
  @$pb.TagNumber(4)
  set vehicleId($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasVehicleId() => $_has(3);
  @$pb.TagNumber(4)
  void clearVehicleId() => clearField(4);

  @$pb.TagNumber(5)
  $core.int get fromSite => $_getIZ(4);
  @$pb.TagNumber(5)
  set fromSite($core.int v) { $_setUnsignedInt32(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasFromSite() => $_has(4);
  @$pb.TagNumber(5)
  void clearFromSite() => clearField(5);

  @$pb.TagNumber(6)
  $core.int get timeoutS => $_getIZ(5);
  @$pb.TagNumber(6)
  set timeoutS($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasTimeoutS() => $_has(5);
  @$pb.TagNumber(6)
  void clearTimeoutS() => clearField(6);
}

class OfferAnswered extends $pb.GeneratedMessage {
  factory OfferAnswered({
    $core.int? offerId,
    OfferAnswer? answer,
  }) {
    final $result = create();
    if (offerId != null) {
      $result.offerId = offerId;
    }
    if (answer != null) {
      $result.answer = answer;
    }
    return $result;
  }
  OfferAnswered._() : super();
  factory OfferAnswered.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory OfferAnswered.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'OfferAnswered', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'offerId', $pb.PbFieldType.OU3)
    ..e<OfferAnswer>(2, _omitFieldNames ? '' : 'answer', $pb.PbFieldType.OE, defaultOrMaker: OfferAnswer.OFFER_ANSWER_UNSPECIFIED, valueOf: OfferAnswer.valueOf, enumValues: OfferAnswer.values)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  OfferAnswered clone() => OfferAnswered()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  OfferAnswered copyWith(void Function(OfferAnswered) updates) => super.copyWith((message) => updates(message as OfferAnswered)) as OfferAnswered;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static OfferAnswered create() => OfferAnswered._();
  OfferAnswered createEmptyInstance() => create();
  static $pb.PbList<OfferAnswered> createRepeated() => $pb.PbList<OfferAnswered>();
  @$core.pragma('dart2js:noInline')
  static OfferAnswered getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<OfferAnswered>(create);
  static OfferAnswered? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get offerId => $_getIZ(0);
  @$pb.TagNumber(1)
  set offerId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasOfferId() => $_has(0);
  @$pb.TagNumber(1)
  void clearOfferId() => clearField(1);

  @$pb.TagNumber(2)
  OfferAnswer get answer => $_getN(1);
  @$pb.TagNumber(2)
  set answer(OfferAnswer v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasAnswer() => $_has(1);
  @$pb.TagNumber(2)
  void clearAnswer() => clearField(2);
}

class VehicleAvailability extends $pb.GeneratedMessage {
  factory VehicleAvailability({
    $core.int? vehicleId,
    $core.bool? available,
  }) {
    final $result = create();
    if (vehicleId != null) {
      $result.vehicleId = vehicleId;
    }
    if (available != null) {
      $result.available = available;
    }
    return $result;
  }
  VehicleAvailability._() : super();
  factory VehicleAvailability.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory VehicleAvailability.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'VehicleAvailability', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'vehicleId', $pb.PbFieldType.OU3)
    ..aOB(2, _omitFieldNames ? '' : 'available')
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  VehicleAvailability clone() => VehicleAvailability()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  VehicleAvailability copyWith(void Function(VehicleAvailability) updates) => super.copyWith((message) => updates(message as VehicleAvailability)) as VehicleAvailability;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static VehicleAvailability create() => VehicleAvailability._();
  VehicleAvailability createEmptyInstance() => create();
  static $pb.PbList<VehicleAvailability> createRepeated() => $pb.PbList<VehicleAvailability>();
  @$core.pragma('dart2js:noInline')
  static VehicleAvailability getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<VehicleAvailability>(create);
  static VehicleAvailability? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get vehicleId => $_getIZ(0);
  @$pb.TagNumber(1)
  set vehicleId($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasVehicleId() => $_has(0);
  @$pb.TagNumber(1)
  void clearVehicleId() => clearField(1);

  @$pb.TagNumber(2)
  $core.bool get available => $_getBF(1);
  @$pb.TagNumber(2)
  set available($core.bool v) { $_setBool(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasAvailable() => $_has(1);
  @$pb.TagNumber(2)
  void clearAvailable() => clearField(2);
}

class Have extends $pb.GeneratedMessage {
  factory Have({
    $core.Iterable<AuthorRanges>? authors,
  }) {
    final $result = create();
    if (authors != null) {
      $result.authors.addAll(authors);
    }
    return $result;
  }
  Have._() : super();
  factory Have.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Have.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Have', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..pc<AuthorRanges>(1, _omitFieldNames ? '' : 'authors', $pb.PbFieldType.PM, subBuilder: AuthorRanges.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Have clone() => Have()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Have copyWith(void Function(Have) updates) => super.copyWith((message) => updates(message as Have)) as Have;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Have create() => Have._();
  Have createEmptyInstance() => create();
  static $pb.PbList<Have> createRepeated() => $pb.PbList<Have>();
  @$core.pragma('dart2js:noInline')
  static Have getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Have>(create);
  static Have? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<AuthorRanges> get authors => $_getList(0);
}

class AuthorRanges extends $pb.GeneratedMessage {
  factory AuthorRanges({
    $core.List<$core.int>? author,
    $core.Iterable<$fixnum.Int64>? ranges,
  }) {
    final $result = create();
    if (author != null) {
      $result.author = author;
    }
    if (ranges != null) {
      $result.ranges.addAll(ranges);
    }
    return $result;
  }
  AuthorRanges._() : super();
  factory AuthorRanges.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory AuthorRanges.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'AuthorRanges', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'author', $pb.PbFieldType.OY)
    ..p<$fixnum.Int64>(2, _omitFieldNames ? '' : 'ranges', $pb.PbFieldType.KU6)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  AuthorRanges clone() => AuthorRanges()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  AuthorRanges copyWith(void Function(AuthorRanges) updates) => super.copyWith((message) => updates(message as AuthorRanges)) as AuthorRanges;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static AuthorRanges create() => AuthorRanges._();
  AuthorRanges createEmptyInstance() => create();
  static $pb.PbList<AuthorRanges> createRepeated() => $pb.PbList<AuthorRanges>();
  @$core.pragma('dart2js:noInline')
  static AuthorRanges getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<AuthorRanges>(create);
  static AuthorRanges? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get author => $_getN(0);
  @$pb.TagNumber(1)
  set author($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasAuthor() => $_has(0);
  @$pb.TagNumber(1)
  void clearAuthor() => clearField(1);

  @$pb.TagNumber(2)
  $core.List<$fixnum.Int64> get ranges => $_getList(1);
}

enum Frame_Kind {
  hello, 
  batch, 
  done, 
  have, 
  notSet
}

class Frame extends $pb.GeneratedMessage {
  factory Frame({
    Hello? hello,
    Batch? batch,
    Done? done,
    Have? have,
  }) {
    final $result = create();
    if (hello != null) {
      $result.hello = hello;
    }
    if (batch != null) {
      $result.batch = batch;
    }
    if (done != null) {
      $result.done = done;
    }
    if (have != null) {
      $result.have = have;
    }
    return $result;
  }
  Frame._() : super();
  factory Frame.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Frame.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static const $core.Map<$core.int, Frame_Kind> _Frame_KindByTag = {
    1 : Frame_Kind.hello,
    2 : Frame_Kind.batch,
    3 : Frame_Kind.done,
    4 : Frame_Kind.have,
    0 : Frame_Kind.notSet
  };
  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Frame', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..oo(0, [1, 2, 3, 4])
    ..aOM<Hello>(1, _omitFieldNames ? '' : 'hello', subBuilder: Hello.create)
    ..aOM<Batch>(2, _omitFieldNames ? '' : 'batch', subBuilder: Batch.create)
    ..aOM<Done>(3, _omitFieldNames ? '' : 'done', subBuilder: Done.create)
    ..aOM<Have>(4, _omitFieldNames ? '' : 'have', subBuilder: Have.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Frame clone() => Frame()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Frame copyWith(void Function(Frame) updates) => super.copyWith((message) => updates(message as Frame)) as Frame;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Frame create() => Frame._();
  Frame createEmptyInstance() => create();
  static $pb.PbList<Frame> createRepeated() => $pb.PbList<Frame>();
  @$core.pragma('dart2js:noInline')
  static Frame getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Frame>(create);
  static Frame? _defaultInstance;

  Frame_Kind whichKind() => _Frame_KindByTag[$_whichOneof(0)]!;
  void clearKind() => clearField($_whichOneof(0));

  @$pb.TagNumber(1)
  Hello get hello => $_getN(0);
  @$pb.TagNumber(1)
  set hello(Hello v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasHello() => $_has(0);
  @$pb.TagNumber(1)
  void clearHello() => clearField(1);
  @$pb.TagNumber(1)
  Hello ensureHello() => $_ensure(0);

  @$pb.TagNumber(2)
  Batch get batch => $_getN(1);
  @$pb.TagNumber(2)
  set batch(Batch v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasBatch() => $_has(1);
  @$pb.TagNumber(2)
  void clearBatch() => clearField(2);
  @$pb.TagNumber(2)
  Batch ensureBatch() => $_ensure(1);

  @$pb.TagNumber(3)
  Done get done => $_getN(2);
  @$pb.TagNumber(3)
  set done(Done v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasDone() => $_has(2);
  @$pb.TagNumber(3)
  void clearDone() => clearField(3);
  @$pb.TagNumber(3)
  Done ensureDone() => $_ensure(2);

  @$pb.TagNumber(4)
  Have get have => $_getN(3);
  @$pb.TagNumber(4)
  set have(Have v) { setField(4, v); }
  @$pb.TagNumber(4)
  $core.bool hasHave() => $_has(3);
  @$pb.TagNumber(4)
  void clearHave() => clearField(4);
  @$pb.TagNumber(4)
  Have ensureHave() => $_ensure(3);
}

class Hello extends $pb.GeneratedMessage {
  factory Hello({
    $core.int? proto,
    $core.List<$core.int>? device,
    $core.String? label,
    $core.int? maxBytes,
    $core.List<$core.int>? haveHash,
    $core.List<$core.int>? knownPeerHash,
    $core.int? dict,
  }) {
    final $result = create();
    if (proto != null) {
      $result.proto = proto;
    }
    if (device != null) {
      $result.device = device;
    }
    if (label != null) {
      $result.label = label;
    }
    if (maxBytes != null) {
      $result.maxBytes = maxBytes;
    }
    if (haveHash != null) {
      $result.haveHash = haveHash;
    }
    if (knownPeerHash != null) {
      $result.knownPeerHash = knownPeerHash;
    }
    if (dict != null) {
      $result.dict = dict;
    }
    return $result;
  }
  Hello._() : super();
  factory Hello.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Hello.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Hello', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'proto', $pb.PbFieldType.OU3)
    ..a<$core.List<$core.int>>(2, _omitFieldNames ? '' : 'device', $pb.PbFieldType.OY)
    ..aOS(3, _omitFieldNames ? '' : 'label')
    ..a<$core.int>(4, _omitFieldNames ? '' : 'maxBytes', $pb.PbFieldType.OU3)
    ..a<$core.List<$core.int>>(5, _omitFieldNames ? '' : 'haveHash', $pb.PbFieldType.OY)
    ..a<$core.List<$core.int>>(6, _omitFieldNames ? '' : 'knownPeerHash', $pb.PbFieldType.OY)
    ..a<$core.int>(7, _omitFieldNames ? '' : 'dict', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Hello clone() => Hello()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Hello copyWith(void Function(Hello) updates) => super.copyWith((message) => updates(message as Hello)) as Hello;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Hello create() => Hello._();
  Hello createEmptyInstance() => create();
  static $pb.PbList<Hello> createRepeated() => $pb.PbList<Hello>();
  @$core.pragma('dart2js:noInline')
  static Hello getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Hello>(create);
  static Hello? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get proto => $_getIZ(0);
  @$pb.TagNumber(1)
  set proto($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasProto() => $_has(0);
  @$pb.TagNumber(1)
  void clearProto() => clearField(1);

  @$pb.TagNumber(2)
  $core.List<$core.int> get device => $_getN(1);
  @$pb.TagNumber(2)
  set device($core.List<$core.int> v) { $_setBytes(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasDevice() => $_has(1);
  @$pb.TagNumber(2)
  void clearDevice() => clearField(2);

  @$pb.TagNumber(3)
  $core.String get label => $_getSZ(2);
  @$pb.TagNumber(3)
  set label($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasLabel() => $_has(2);
  @$pb.TagNumber(3)
  void clearLabel() => clearField(3);

  @$pb.TagNumber(4)
  $core.int get maxBytes => $_getIZ(3);
  @$pb.TagNumber(4)
  set maxBytes($core.int v) { $_setUnsignedInt32(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasMaxBytes() => $_has(3);
  @$pb.TagNumber(4)
  void clearMaxBytes() => clearField(4);

  @$pb.TagNumber(5)
  $core.List<$core.int> get haveHash => $_getN(4);
  @$pb.TagNumber(5)
  set haveHash($core.List<$core.int> v) { $_setBytes(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasHaveHash() => $_has(4);
  @$pb.TagNumber(5)
  void clearHaveHash() => clearField(5);

  @$pb.TagNumber(6)
  $core.List<$core.int> get knownPeerHash => $_getN(5);
  @$pb.TagNumber(6)
  set knownPeerHash($core.List<$core.int> v) { $_setBytes(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasKnownPeerHash() => $_has(5);
  @$pb.TagNumber(6)
  void clearKnownPeerHash() => clearField(6);

  @$pb.TagNumber(7)
  $core.int get dict => $_getIZ(6);
  @$pb.TagNumber(7)
  set dict($core.int v) { $_setUnsignedInt32(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasDict() => $_has(6);
  @$pb.TagNumber(7)
  void clearDict() => clearField(7);
}

class Batch extends $pb.GeneratedMessage {
  factory Batch({
    $core.List<$core.int>? data,
    Codec? codec,
    $core.int? dict,
  }) {
    final $result = create();
    if (data != null) {
      $result.data = data;
    }
    if (codec != null) {
      $result.codec = codec;
    }
    if (dict != null) {
      $result.dict = dict;
    }
    return $result;
  }
  Batch._() : super();
  factory Batch.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Batch.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Batch', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'data', $pb.PbFieldType.OY)
    ..e<Codec>(2, _omitFieldNames ? '' : 'codec', $pb.PbFieldType.OE, defaultOrMaker: Codec.RAW, valueOf: Codec.valueOf, enumValues: Codec.values)
    ..a<$core.int>(3, _omitFieldNames ? '' : 'dict', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Batch clone() => Batch()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Batch copyWith(void Function(Batch) updates) => super.copyWith((message) => updates(message as Batch)) as Batch;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Batch create() => Batch._();
  Batch createEmptyInstance() => create();
  static $pb.PbList<Batch> createRepeated() => $pb.PbList<Batch>();
  @$core.pragma('dart2js:noInline')
  static Batch getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Batch>(create);
  static Batch? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get data => $_getN(0);
  @$pb.TagNumber(1)
  set data($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasData() => $_has(0);
  @$pb.TagNumber(1)
  void clearData() => clearField(1);

  @$pb.TagNumber(2)
  Codec get codec => $_getN(1);
  @$pb.TagNumber(2)
  set codec(Codec v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasCodec() => $_has(1);
  @$pb.TagNumber(2)
  void clearCodec() => clearField(2);

  @$pb.TagNumber(3)
  $core.int get dict => $_getIZ(2);
  @$pb.TagNumber(3)
  set dict($core.int v) { $_setUnsignedInt32(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasDict() => $_has(2);
  @$pb.TagNumber(3)
  void clearDict() => clearField(3);
}

class EventList extends $pb.GeneratedMessage {
  factory EventList({
    $core.Iterable<SignedEvent>? events,
  }) {
    final $result = create();
    if (events != null) {
      $result.events.addAll(events);
    }
    return $result;
  }
  EventList._() : super();
  factory EventList.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory EventList.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'EventList', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..pc<SignedEvent>(1, _omitFieldNames ? '' : 'events', $pb.PbFieldType.PM, subBuilder: SignedEvent.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  EventList clone() => EventList()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  EventList copyWith(void Function(EventList) updates) => super.copyWith((message) => updates(message as EventList)) as EventList;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static EventList create() => EventList._();
  EventList createEmptyInstance() => create();
  static $pb.PbList<EventList> createRepeated() => $pb.PbList<EventList>();
  @$core.pragma('dart2js:noInline')
  static EventList getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<EventList>(create);
  static EventList? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<SignedEvent> get events => $_getList(0);
}

class Done extends $pb.GeneratedMessage {
  factory Done({
    $core.int? sent,
    $core.Iterable<HopReport>? hops,
  }) {
    final $result = create();
    if (sent != null) {
      $result.sent = sent;
    }
    if (hops != null) {
      $result.hops.addAll(hops);
    }
    return $result;
  }
  Done._() : super();
  factory Done.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory Done.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'Done', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.int>(1, _omitFieldNames ? '' : 'sent', $pb.PbFieldType.OU3)
    ..pc<HopReport>(2, _omitFieldNames ? '' : 'hops', $pb.PbFieldType.PM, subBuilder: HopReport.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  Done clone() => Done()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  Done copyWith(void Function(Done) updates) => super.copyWith((message) => updates(message as Done)) as Done;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static Done create() => Done._();
  Done createEmptyInstance() => create();
  static $pb.PbList<Done> createRepeated() => $pb.PbList<Done>();
  @$core.pragma('dart2js:noInline')
  static Done getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<Done>(create);
  static Done? _defaultInstance;

  @$pb.TagNumber(1)
  $core.int get sent => $_getIZ(0);
  @$pb.TagNumber(1)
  set sent($core.int v) { $_setUnsignedInt32(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasSent() => $_has(0);
  @$pb.TagNumber(1)
  void clearSent() => clearField(1);

  @$pb.TagNumber(2)
  $core.List<HopReport> get hops => $_getList(1);
}

class SyncRequest extends $pb.GeneratedMessage {
  factory SyncRequest({
    Hello? hello,
    Have? have,
    Batch? batch,
    $core.Iterable<HopReport>? hops,
  }) {
    final $result = create();
    if (hello != null) {
      $result.hello = hello;
    }
    if (have != null) {
      $result.have = have;
    }
    if (batch != null) {
      $result.batch = batch;
    }
    if (hops != null) {
      $result.hops.addAll(hops);
    }
    return $result;
  }
  SyncRequest._() : super();
  factory SyncRequest.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SyncRequest.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SyncRequest', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..aOM<Hello>(1, _omitFieldNames ? '' : 'hello', subBuilder: Hello.create)
    ..aOM<Have>(2, _omitFieldNames ? '' : 'have', subBuilder: Have.create)
    ..aOM<Batch>(3, _omitFieldNames ? '' : 'batch', subBuilder: Batch.create)
    ..pc<HopReport>(4, _omitFieldNames ? '' : 'hops', $pb.PbFieldType.PM, subBuilder: HopReport.create)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SyncRequest clone() => SyncRequest()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SyncRequest copyWith(void Function(SyncRequest) updates) => super.copyWith((message) => updates(message as SyncRequest)) as SyncRequest;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SyncRequest create() => SyncRequest._();
  SyncRequest createEmptyInstance() => create();
  static $pb.PbList<SyncRequest> createRepeated() => $pb.PbList<SyncRequest>();
  @$core.pragma('dart2js:noInline')
  static SyncRequest getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SyncRequest>(create);
  static SyncRequest? _defaultInstance;

  @$pb.TagNumber(1)
  Hello get hello => $_getN(0);
  @$pb.TagNumber(1)
  set hello(Hello v) { setField(1, v); }
  @$pb.TagNumber(1)
  $core.bool hasHello() => $_has(0);
  @$pb.TagNumber(1)
  void clearHello() => clearField(1);
  @$pb.TagNumber(1)
  Hello ensureHello() => $_ensure(0);

  @$pb.TagNumber(2)
  Have get have => $_getN(1);
  @$pb.TagNumber(2)
  set have(Have v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasHave() => $_has(1);
  @$pb.TagNumber(2)
  void clearHave() => clearField(2);
  @$pb.TagNumber(2)
  Have ensureHave() => $_ensure(1);

  @$pb.TagNumber(3)
  Batch get batch => $_getN(2);
  @$pb.TagNumber(3)
  set batch(Batch v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasBatch() => $_has(2);
  @$pb.TagNumber(3)
  void clearBatch() => clearField(3);
  @$pb.TagNumber(3)
  Batch ensureBatch() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.List<HopReport> get hops => $_getList(3);
}

class SyncResponse extends $pb.GeneratedMessage {
  factory SyncResponse({
    $core.List<$core.int>? haveHash,
    Have? have,
    Batch? batch,
    $core.bool? more,
    $core.bool? needHave,
    $core.int? rejected,
    $fixnum.Int64? serverMs,
  }) {
    final $result = create();
    if (haveHash != null) {
      $result.haveHash = haveHash;
    }
    if (have != null) {
      $result.have = have;
    }
    if (batch != null) {
      $result.batch = batch;
    }
    if (more != null) {
      $result.more = more;
    }
    if (needHave != null) {
      $result.needHave = needHave;
    }
    if (rejected != null) {
      $result.rejected = rejected;
    }
    if (serverMs != null) {
      $result.serverMs = serverMs;
    }
    return $result;
  }
  SyncResponse._() : super();
  factory SyncResponse.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory SyncResponse.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'SyncResponse', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'haveHash', $pb.PbFieldType.OY)
    ..aOM<Have>(2, _omitFieldNames ? '' : 'have', subBuilder: Have.create)
    ..aOM<Batch>(3, _omitFieldNames ? '' : 'batch', subBuilder: Batch.create)
    ..aOB(4, _omitFieldNames ? '' : 'more')
    ..aOB(5, _omitFieldNames ? '' : 'needHave')
    ..a<$core.int>(6, _omitFieldNames ? '' : 'rejected', $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(7, _omitFieldNames ? '' : 'serverMs', $pb.PbFieldType.OF6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  SyncResponse clone() => SyncResponse()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  SyncResponse copyWith(void Function(SyncResponse) updates) => super.copyWith((message) => updates(message as SyncResponse)) as SyncResponse;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static SyncResponse create() => SyncResponse._();
  SyncResponse createEmptyInstance() => create();
  static $pb.PbList<SyncResponse> createRepeated() => $pb.PbList<SyncResponse>();
  @$core.pragma('dart2js:noInline')
  static SyncResponse getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<SyncResponse>(create);
  static SyncResponse? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get haveHash => $_getN(0);
  @$pb.TagNumber(1)
  set haveHash($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasHaveHash() => $_has(0);
  @$pb.TagNumber(1)
  void clearHaveHash() => clearField(1);

  @$pb.TagNumber(2)
  Have get have => $_getN(1);
  @$pb.TagNumber(2)
  set have(Have v) { setField(2, v); }
  @$pb.TagNumber(2)
  $core.bool hasHave() => $_has(1);
  @$pb.TagNumber(2)
  void clearHave() => clearField(2);
  @$pb.TagNumber(2)
  Have ensureHave() => $_ensure(1);

  @$pb.TagNumber(3)
  Batch get batch => $_getN(2);
  @$pb.TagNumber(3)
  set batch(Batch v) { setField(3, v); }
  @$pb.TagNumber(3)
  $core.bool hasBatch() => $_has(2);
  @$pb.TagNumber(3)
  void clearBatch() => clearField(3);
  @$pb.TagNumber(3)
  Batch ensureBatch() => $_ensure(2);

  @$pb.TagNumber(4)
  $core.bool get more => $_getBF(3);
  @$pb.TagNumber(4)
  set more($core.bool v) { $_setBool(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasMore() => $_has(3);
  @$pb.TagNumber(4)
  void clearMore() => clearField(4);

  @$pb.TagNumber(5)
  $core.bool get needHave => $_getBF(4);
  @$pb.TagNumber(5)
  set needHave($core.bool v) { $_setBool(4, v); }
  @$pb.TagNumber(5)
  $core.bool hasNeedHave() => $_has(4);
  @$pb.TagNumber(5)
  void clearNeedHave() => clearField(5);

  @$pb.TagNumber(6)
  $core.int get rejected => $_getIZ(5);
  @$pb.TagNumber(6)
  set rejected($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasRejected() => $_has(5);
  @$pb.TagNumber(6)
  void clearRejected() => clearField(6);

  @$pb.TagNumber(7)
  $fixnum.Int64 get serverMs => $_getI64(6);
  @$pb.TagNumber(7)
  set serverMs($fixnum.Int64 v) { $_setInt64(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasServerMs() => $_has(6);
  @$pb.TagNumber(7)
  void clearServerMs() => clearField(7);
}

class EventKey extends $pb.GeneratedMessage {
  factory EventKey({
    $core.List<$core.int>? author,
    $fixnum.Int64? seq,
  }) {
    final $result = create();
    if (author != null) {
      $result.author = author;
    }
    if (seq != null) {
      $result.seq = seq;
    }
    return $result;
  }
  EventKey._() : super();
  factory EventKey.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory EventKey.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'EventKey', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'author', $pb.PbFieldType.OY)
    ..a<$fixnum.Int64>(2, _omitFieldNames ? '' : 'seq', $pb.PbFieldType.OU6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  EventKey clone() => EventKey()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  EventKey copyWith(void Function(EventKey) updates) => super.copyWith((message) => updates(message as EventKey)) as EventKey;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static EventKey create() => EventKey._();
  EventKey createEmptyInstance() => create();
  static $pb.PbList<EventKey> createRepeated() => $pb.PbList<EventKey>();
  @$core.pragma('dart2js:noInline')
  static EventKey getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<EventKey>(create);
  static EventKey? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get author => $_getN(0);
  @$pb.TagNumber(1)
  set author($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasAuthor() => $_has(0);
  @$pb.TagNumber(1)
  void clearAuthor() => clearField(1);

  @$pb.TagNumber(2)
  $fixnum.Int64 get seq => $_getI64(1);
  @$pb.TagNumber(2)
  set seq($fixnum.Int64 v) { $_setInt64(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasSeq() => $_has(1);
  @$pb.TagNumber(2)
  void clearSeq() => clearField(2);
}

class HopReport extends $pb.GeneratedMessage {
  factory HopReport({
    $core.List<$core.int>? fromDevice,
    $core.List<$core.int>? toDevice,
    $core.String? fromLabel,
    $core.String? toLabel,
    Transport? transport,
    $core.int? bytes,
    $core.int? events,
    $core.int? rejected,
    $fixnum.Int64? atMs,
    $core.Iterable<EventKey>? sample,
    $core.int? rawBytes,
  }) {
    final $result = create();
    if (fromDevice != null) {
      $result.fromDevice = fromDevice;
    }
    if (toDevice != null) {
      $result.toDevice = toDevice;
    }
    if (fromLabel != null) {
      $result.fromLabel = fromLabel;
    }
    if (toLabel != null) {
      $result.toLabel = toLabel;
    }
    if (transport != null) {
      $result.transport = transport;
    }
    if (bytes != null) {
      $result.bytes = bytes;
    }
    if (events != null) {
      $result.events = events;
    }
    if (rejected != null) {
      $result.rejected = rejected;
    }
    if (atMs != null) {
      $result.atMs = atMs;
    }
    if (sample != null) {
      $result.sample.addAll(sample);
    }
    if (rawBytes != null) {
      $result.rawBytes = rawBytes;
    }
    return $result;
  }
  HopReport._() : super();
  factory HopReport.fromBuffer($core.List<$core.int> i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromBuffer(i, r);
  factory HopReport.fromJson($core.String i, [$pb.ExtensionRegistry r = $pb.ExtensionRegistry.EMPTY]) => create()..mergeFromJson(i, r);

  static final $pb.BuilderInfo _i = $pb.BuilderInfo(_omitMessageNames ? '' : 'HopReport', package: const $pb.PackageName(_omitMessageNames ? '' : 'sztafeta.v1'), createEmptyInstance: create)
    ..a<$core.List<$core.int>>(1, _omitFieldNames ? '' : 'fromDevice', $pb.PbFieldType.OY)
    ..a<$core.List<$core.int>>(2, _omitFieldNames ? '' : 'toDevice', $pb.PbFieldType.OY)
    ..aOS(3, _omitFieldNames ? '' : 'fromLabel')
    ..aOS(4, _omitFieldNames ? '' : 'toLabel')
    ..e<Transport>(5, _omitFieldNames ? '' : 'transport', $pb.PbFieldType.OE, defaultOrMaker: Transport.TRANSPORT_UNSPECIFIED, valueOf: Transport.valueOf, enumValues: Transport.values)
    ..a<$core.int>(6, _omitFieldNames ? '' : 'bytes', $pb.PbFieldType.OU3)
    ..a<$core.int>(7, _omitFieldNames ? '' : 'events', $pb.PbFieldType.OU3)
    ..a<$core.int>(8, _omitFieldNames ? '' : 'rejected', $pb.PbFieldType.OU3)
    ..a<$fixnum.Int64>(9, _omitFieldNames ? '' : 'atMs', $pb.PbFieldType.OF6, defaultOrMaker: $fixnum.Int64.ZERO)
    ..pc<EventKey>(10, _omitFieldNames ? '' : 'sample', $pb.PbFieldType.PM, subBuilder: EventKey.create)
    ..a<$core.int>(11, _omitFieldNames ? '' : 'rawBytes', $pb.PbFieldType.OU3)
    ..hasRequiredFields = false
  ;

  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.deepCopy] instead. '
  'Will be removed in next major version')
  HopReport clone() => HopReport()..mergeFromMessage(this);
  @$core.Deprecated(
  'Using this can add significant overhead to your binary. '
  'Use [GeneratedMessageGenericExtensions.rebuild] instead. '
  'Will be removed in next major version')
  HopReport copyWith(void Function(HopReport) updates) => super.copyWith((message) => updates(message as HopReport)) as HopReport;

  $pb.BuilderInfo get info_ => _i;

  @$core.pragma('dart2js:noInline')
  static HopReport create() => HopReport._();
  HopReport createEmptyInstance() => create();
  static $pb.PbList<HopReport> createRepeated() => $pb.PbList<HopReport>();
  @$core.pragma('dart2js:noInline')
  static HopReport getDefault() => _defaultInstance ??= $pb.GeneratedMessage.$_defaultFor<HopReport>(create);
  static HopReport? _defaultInstance;

  @$pb.TagNumber(1)
  $core.List<$core.int> get fromDevice => $_getN(0);
  @$pb.TagNumber(1)
  set fromDevice($core.List<$core.int> v) { $_setBytes(0, v); }
  @$pb.TagNumber(1)
  $core.bool hasFromDevice() => $_has(0);
  @$pb.TagNumber(1)
  void clearFromDevice() => clearField(1);

  @$pb.TagNumber(2)
  $core.List<$core.int> get toDevice => $_getN(1);
  @$pb.TagNumber(2)
  set toDevice($core.List<$core.int> v) { $_setBytes(1, v); }
  @$pb.TagNumber(2)
  $core.bool hasToDevice() => $_has(1);
  @$pb.TagNumber(2)
  void clearToDevice() => clearField(2);

  @$pb.TagNumber(3)
  $core.String get fromLabel => $_getSZ(2);
  @$pb.TagNumber(3)
  set fromLabel($core.String v) { $_setString(2, v); }
  @$pb.TagNumber(3)
  $core.bool hasFromLabel() => $_has(2);
  @$pb.TagNumber(3)
  void clearFromLabel() => clearField(3);

  @$pb.TagNumber(4)
  $core.String get toLabel => $_getSZ(3);
  @$pb.TagNumber(4)
  set toLabel($core.String v) { $_setString(3, v); }
  @$pb.TagNumber(4)
  $core.bool hasToLabel() => $_has(3);
  @$pb.TagNumber(4)
  void clearToLabel() => clearField(4);

  @$pb.TagNumber(5)
  Transport get transport => $_getN(4);
  @$pb.TagNumber(5)
  set transport(Transport v) { setField(5, v); }
  @$pb.TagNumber(5)
  $core.bool hasTransport() => $_has(4);
  @$pb.TagNumber(5)
  void clearTransport() => clearField(5);

  @$pb.TagNumber(6)
  $core.int get bytes => $_getIZ(5);
  @$pb.TagNumber(6)
  set bytes($core.int v) { $_setUnsignedInt32(5, v); }
  @$pb.TagNumber(6)
  $core.bool hasBytes() => $_has(5);
  @$pb.TagNumber(6)
  void clearBytes() => clearField(6);

  @$pb.TagNumber(7)
  $core.int get events => $_getIZ(6);
  @$pb.TagNumber(7)
  set events($core.int v) { $_setUnsignedInt32(6, v); }
  @$pb.TagNumber(7)
  $core.bool hasEvents() => $_has(6);
  @$pb.TagNumber(7)
  void clearEvents() => clearField(7);

  @$pb.TagNumber(8)
  $core.int get rejected => $_getIZ(7);
  @$pb.TagNumber(8)
  set rejected($core.int v) { $_setUnsignedInt32(7, v); }
  @$pb.TagNumber(8)
  $core.bool hasRejected() => $_has(7);
  @$pb.TagNumber(8)
  void clearRejected() => clearField(8);

  @$pb.TagNumber(9)
  $fixnum.Int64 get atMs => $_getI64(8);
  @$pb.TagNumber(9)
  set atMs($fixnum.Int64 v) { $_setInt64(8, v); }
  @$pb.TagNumber(9)
  $core.bool hasAtMs() => $_has(8);
  @$pb.TagNumber(9)
  void clearAtMs() => clearField(9);

  @$pb.TagNumber(10)
  $core.List<EventKey> get sample => $_getList(9);

  @$pb.TagNumber(11)
  $core.int get rawBytes => $_getIZ(10);
  @$pb.TagNumber(11)
  set rawBytes($core.int v) { $_setUnsignedInt32(10, v); }
  @$pb.TagNumber(11)
  $core.bool hasRawBytes() => $_has(10);
  @$pb.TagNumber(11)
  void clearRawBytes() => clearField(11);
}


const _omitFieldNames = $core.bool.fromEnvironment('protobuf.omit_field_names');
const _omitMessageNames = $core.bool.fromEnvironment('protobuf.omit_message_names');
