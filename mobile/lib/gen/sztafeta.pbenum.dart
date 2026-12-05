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

import 'package:protobuf/protobuf.dart' as $pb;

class Role extends $pb.ProtobufEnum {
  static const Role ROLE_UNSPECIFIED = Role._(0, _omitEnumNames ? '' : 'ROLE_UNSPECIFIED');
  static const Role HQ = Role._(1, _omitEnumNames ? '' : 'HQ');
  static const Role DISPATCHER = Role._(2, _omitEnumNames ? '' : 'DISPATCHER');
  static const Role DRIVER = Role._(3, _omitEnumNames ? '' : 'DRIVER');
  static const Role FACILITY = Role._(4, _omitEnumNames ? '' : 'FACILITY');
  static const Role WAREHOUSE = Role._(5, _omitEnumNames ? '' : 'WAREHOUSE');

  static const $core.List<Role> values = <Role> [
    ROLE_UNSPECIFIED,
    HQ,
    DISPATCHER,
    DRIVER,
    FACILITY,
    WAREHOUSE,
  ];

  static final $core.Map<$core.int, Role> _byValue = $pb.ProtobufEnum.initByValue(values);
  static Role? valueOf($core.int value) => _byValue[value];

  const Role._($core.int v, $core.String n) : super(v, n);
}

class Product extends $pb.ProtobufEnum {
  static const Product PRODUCT_UNSPECIFIED = Product._(0, _omitEnumNames ? '' : 'PRODUCT_UNSPECIFIED');
  static const Product WATER = Product._(1, _omitEnumNames ? '' : 'WATER');
  static const Product FOOD = Product._(2, _omitEnumNames ? '' : 'FOOD');
  static const Product MEDS = Product._(3, _omitEnumNames ? '' : 'MEDS');
  static const Product FUEL = Product._(4, _omitEnumNames ? '' : 'FUEL');
  static const Product BLANKETS = Product._(5, _omitEnumNames ? '' : 'BLANKETS');
  static const Product GENERATOR = Product._(6, _omitEnumNames ? '' : 'GENERATOR');

  static const $core.List<Product> values = <Product> [
    PRODUCT_UNSPECIFIED,
    WATER,
    FOOD,
    MEDS,
    FUEL,
    BLANKETS,
    GENERATOR,
  ];

  static final $core.Map<$core.int, Product> _byValue = $pb.ProtobufEnum.initByValue(values);
  static Product? valueOf($core.int value) => _byValue[value];

  const Product._($core.int v, $core.String n) : super(v, n);
}

class SiteKind extends $pb.ProtobufEnum {
  static const SiteKind SITE_KIND_UNSPECIFIED = SiteKind._(0, _omitEnumNames ? '' : 'SITE_KIND_UNSPECIFIED');
  static const SiteKind HOSPITAL = SiteKind._(1, _omitEnumNames ? '' : 'HOSPITAL');
  static const SiteKind AID_POINT = SiteKind._(2, _omitEnumNames ? '' : 'AID_POINT');
  static const SiteKind SHELTER = SiteKind._(3, _omitEnumNames ? '' : 'SHELTER');
  static const SiteKind WATER_POINT = SiteKind._(4, _omitEnumNames ? '' : 'WATER_POINT');
  static const SiteKind WAREHOUSE_SITE = SiteKind._(5, _omitEnumNames ? '' : 'WAREHOUSE_SITE');

  static const $core.List<SiteKind> values = <SiteKind> [
    SITE_KIND_UNSPECIFIED,
    HOSPITAL,
    AID_POINT,
    SHELTER,
    WATER_POINT,
    WAREHOUSE_SITE,
  ];

  static final $core.Map<$core.int, SiteKind> _byValue = $pb.ProtobufEnum.initByValue(values);
  static SiteKind? valueOf($core.int value) => _byValue[value];

  const SiteKind._($core.int v, $core.String n) : super(v, n);
}

class Availability extends $pb.ProtobufEnum {
  static const Availability AVAILABILITY_UNSPECIFIED = Availability._(0, _omitEnumNames ? '' : 'AVAILABILITY_UNSPECIFIED');
  static const Availability OPEN = Availability._(1, _omitEnumNames ? '' : 'OPEN');
  static const Availability LIMITED = Availability._(2, _omitEnumNames ? '' : 'LIMITED');
  static const Availability FULL = Availability._(3, _omitEnumNames ? '' : 'FULL');
  static const Availability CLOSED = Availability._(4, _omitEnumNames ? '' : 'CLOSED');

  static const $core.List<Availability> values = <Availability> [
    AVAILABILITY_UNSPECIFIED,
    OPEN,
    LIMITED,
    FULL,
    CLOSED,
  ];

  static final $core.Map<$core.int, Availability> _byValue = $pb.ProtobufEnum.initByValue(values);
  static Availability? valueOf($core.int value) => _byValue[value];

  const Availability._($core.int v, $core.String n) : super(v, n);
}

class ObstructionKind extends $pb.ProtobufEnum {
  static const ObstructionKind OBSTRUCTION_KIND_UNSPECIFIED = ObstructionKind._(0, _omitEnumNames ? '' : 'OBSTRUCTION_KIND_UNSPECIFIED');
  static const ObstructionKind BLOCKED = ObstructionKind._(1, _omitEnumNames ? '' : 'BLOCKED');
  static const ObstructionKind FLOODED = ObstructionKind._(2, _omitEnumNames ? '' : 'FLOODED');
  static const ObstructionKind BRIDGE_OUT = ObstructionKind._(3, _omitEnumNames ? '' : 'BRIDGE_OUT');
  static const ObstructionKind ACCIDENT = ObstructionKind._(4, _omitEnumNames ? '' : 'ACCIDENT');
  static const ObstructionKind DEBRIS = ObstructionKind._(5, _omitEnumNames ? '' : 'DEBRIS');

  static const $core.List<ObstructionKind> values = <ObstructionKind> [
    OBSTRUCTION_KIND_UNSPECIFIED,
    BLOCKED,
    FLOODED,
    BRIDGE_OUT,
    ACCIDENT,
    DEBRIS,
  ];

  static final $core.Map<$core.int, ObstructionKind> _byValue = $pb.ProtobufEnum.initByValue(values);
  static ObstructionKind? valueOf($core.int value) => _byValue[value];

  const ObstructionKind._($core.int v, $core.String n) : super(v, n);
}

class Stage extends $pb.ProtobufEnum {
  static const Stage STAGE_UNSPECIFIED = Stage._(0, _omitEnumNames ? '' : 'STAGE_UNSPECIFIED');
  static const Stage PICKED_UP = Stage._(1, _omitEnumNames ? '' : 'PICKED_UP');
  static const Stage DELIVERED = Stage._(2, _omitEnumNames ? '' : 'DELIVERED');
  static const Stage FAILED = Stage._(3, _omitEnumNames ? '' : 'FAILED');

  static const $core.List<Stage> values = <Stage> [
    STAGE_UNSPECIFIED,
    PICKED_UP,
    DELIVERED,
    FAILED,
  ];

  static final $core.Map<$core.int, Stage> _byValue = $pb.ProtobufEnum.initByValue(values);
  static Stage? valueOf($core.int value) => _byValue[value];

  const Stage._($core.int v, $core.String n) : super(v, n);
}

class ProposalKind extends $pb.ProtobufEnum {
  static const ProposalKind PROPOSAL_KIND_UNSPECIFIED = ProposalKind._(0, _omitEnumNames ? '' : 'PROPOSAL_KIND_UNSPECIFIED');
  static const ProposalKind ADD = ProposalKind._(1, _omitEnumNames ? '' : 'ADD');
  static const ProposalKind CANCEL = ProposalKind._(2, _omitEnumNames ? '' : 'CANCEL');

  static const $core.List<ProposalKind> values = <ProposalKind> [
    PROPOSAL_KIND_UNSPECIFIED,
    ADD,
    CANCEL,
  ];

  static final $core.Map<$core.int, ProposalKind> _byValue = $pb.ProtobufEnum.initByValue(values);
  static ProposalKind? valueOf($core.int value) => _byValue[value];

  const ProposalKind._($core.int v, $core.String n) : super(v, n);
}

class OfferAnswer extends $pb.ProtobufEnum {
  static const OfferAnswer OFFER_ANSWER_UNSPECIFIED = OfferAnswer._(0, _omitEnumNames ? '' : 'OFFER_ANSWER_UNSPECIFIED');
  static const OfferAnswer ACCEPT = OfferAnswer._(1, _omitEnumNames ? '' : 'ACCEPT');
  static const OfferAnswer REJECT = OfferAnswer._(2, _omitEnumNames ? '' : 'REJECT');
  static const OfferAnswer EXPIRED = OfferAnswer._(3, _omitEnumNames ? '' : 'EXPIRED');

  static const $core.List<OfferAnswer> values = <OfferAnswer> [
    OFFER_ANSWER_UNSPECIFIED,
    ACCEPT,
    REJECT,
    EXPIRED,
  ];

  static final $core.Map<$core.int, OfferAnswer> _byValue = $pb.ProtobufEnum.initByValue(values);
  static OfferAnswer? valueOf($core.int value) => _byValue[value];

  const OfferAnswer._($core.int v, $core.String n) : super(v, n);
}

class OrderStatus extends $pb.ProtobufEnum {
  static const OrderStatus ORDER_STATUS_UNSPECIFIED = OrderStatus._(0, _omitEnumNames ? '' : 'ORDER_STATUS_UNSPECIFIED');
  static const OrderStatus ACTIVE = OrderStatus._(1, _omitEnumNames ? '' : 'ACTIVE');
  static const OrderStatus CANCELLED = OrderStatus._(2, _omitEnumNames ? '' : 'CANCELLED');

  static const $core.List<OrderStatus> values = <OrderStatus> [
    ORDER_STATUS_UNSPECIFIED,
    ACTIVE,
    CANCELLED,
  ];

  static final $core.Map<$core.int, OrderStatus> _byValue = $pb.ProtobufEnum.initByValue(values);
  static OrderStatus? valueOf($core.int value) => _byValue[value];

  const OrderStatus._($core.int v, $core.String n) : super(v, n);
}

class WhyCode extends $pb.ProtobufEnum {
  static const WhyCode WHY_UNSPECIFIED = WhyCode._(0, _omitEnumNames ? '' : 'WHY_UNSPECIFIED');
  static const WhyCode FASTEST = WhyCode._(1, _omitEnumNames ? '' : 'FASTEST');
  static const WhyCode ONLY_CAPACITY = WhyCode._(2, _omitEnumNames ? '' : 'ONLY_CAPACITY');
  static const WhyCode AFTER_REFUSAL = WhyCode._(3, _omitEnumNames ? '' : 'AFTER_REFUSAL');
  static const WhyCode UNCHANGED = WhyCode._(4, _omitEnumNames ? '' : 'UNCHANGED');
  static const WhyCode ONLY_AVAILABLE = WhyCode._(5, _omitEnumNames ? '' : 'ONLY_AVAILABLE');
  static const WhyCode AFTER_EXPIRY = WhyCode._(6, _omitEnumNames ? '' : 'AFTER_EXPIRY');

  static const $core.List<WhyCode> values = <WhyCode> [
    WHY_UNSPECIFIED,
    FASTEST,
    ONLY_CAPACITY,
    AFTER_REFUSAL,
    UNCHANGED,
    ONLY_AVAILABLE,
    AFTER_EXPIRY,
  ];

  static final $core.Map<$core.int, WhyCode> _byValue = $pb.ProtobufEnum.initByValue(values);
  static WhyCode? valueOf($core.int value) => _byValue[value];

  const WhyCode._($core.int v, $core.String n) : super(v, n);
}

class Transport extends $pb.ProtobufEnum {
  static const Transport TRANSPORT_UNSPECIFIED = Transport._(0, _omitEnumNames ? '' : 'TRANSPORT_UNSPECIFIED');
  static const Transport HTTP = Transport._(1, _omitEnumNames ? '' : 'HTTP');
  static const Transport NEARBY = Transport._(2, _omitEnumNames ? '' : 'NEARBY');
  static const Transport LAN = Transport._(3, _omitEnumNames ? '' : 'LAN');
  static const Transport SIM = Transport._(4, _omitEnumNames ? '' : 'SIM');

  static const $core.List<Transport> values = <Transport> [
    TRANSPORT_UNSPECIFIED,
    HTTP,
    NEARBY,
    LAN,
    SIM,
  ];

  static final $core.Map<$core.int, Transport> _byValue = $pb.ProtobufEnum.initByValue(values);
  static Transport? valueOf($core.int value) => _byValue[value];

  const Transport._($core.int v, $core.String n) : super(v, n);
}

class Codec extends $pb.ProtobufEnum {
  static const Codec RAW = Codec._(0, _omitEnumNames ? '' : 'RAW');
  static const Codec DEFLATE = Codec._(1, _omitEnumNames ? '' : 'DEFLATE');
  static const Codec DEFLATE_DICT = Codec._(2, _omitEnumNames ? '' : 'DEFLATE_DICT');

  static const $core.List<Codec> values = <Codec> [
    RAW,
    DEFLATE,
    DEFLATE_DICT,
  ];

  static final $core.Map<$core.int, Codec> _byValue = $pb.ProtobufEnum.initByValue(values);
  static Codec? valueOf($core.int value) => _byValue[value];

  const Codec._($core.int v, $core.String n) : super(v, n);
}


const _omitEnumNames = $core.bool.fromEnvironment('protobuf.omit_enum_names');
