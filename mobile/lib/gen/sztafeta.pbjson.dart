//
//  Generated code. Do not modify.
//  source: sztafeta.proto
//
// @dart = 2.12

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_final_fields
// ignore_for_file: unnecessary_import, unnecessary_this, unused_import

import 'dart:convert' as $convert;
import 'dart:core' as $core;
import 'dart:typed_data' as $typed_data;

@$core.Deprecated('Use roleDescriptor instead')
const Role$json = {
  '1': 'Role',
  '2': [
    {'1': 'ROLE_UNSPECIFIED', '2': 0},
    {'1': 'HQ', '2': 1},
    {'1': 'DISPATCHER', '2': 2},
    {'1': 'DRIVER', '2': 3},
    {'1': 'FACILITY', '2': 4},
    {'1': 'WAREHOUSE', '2': 5},
  ],
};

/// Descriptor for `Role`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List roleDescriptor = $convert.base64Decode(
    'CgRSb2xlEhQKEFJPTEVfVU5TUEVDSUZJRUQQABIGCgJIURABEg4KCkRJU1BBVENIRVIQAhIKCg'
    'ZEUklWRVIQAxIMCghGQUNJTElUWRAEEg0KCVdBUkVIT1VTRRAF');

@$core.Deprecated('Use productDescriptor instead')
const Product$json = {
  '1': 'Product',
  '2': [
    {'1': 'PRODUCT_UNSPECIFIED', '2': 0},
    {'1': 'WATER', '2': 1},
    {'1': 'FOOD', '2': 2},
    {'1': 'MEDS', '2': 3},
    {'1': 'FUEL', '2': 4},
    {'1': 'BLANKETS', '2': 5},
    {'1': 'GENERATOR', '2': 6},
  ],
};

/// Descriptor for `Product`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List productDescriptor = $convert.base64Decode(
    'CgdQcm9kdWN0EhcKE1BST0RVQ1RfVU5TUEVDSUZJRUQQABIJCgVXQVRFUhABEggKBEZPT0QQAh'
    'IICgRNRURTEAMSCAoERlVFTBAEEgwKCEJMQU5LRVRTEAUSDQoJR0VORVJBVE9SEAY=');

@$core.Deprecated('Use siteKindDescriptor instead')
const SiteKind$json = {
  '1': 'SiteKind',
  '2': [
    {'1': 'SITE_KIND_UNSPECIFIED', '2': 0},
    {'1': 'HOSPITAL', '2': 1},
    {'1': 'AID_POINT', '2': 2},
    {'1': 'SHELTER', '2': 3},
    {'1': 'WATER_POINT', '2': 4},
    {'1': 'WAREHOUSE_SITE', '2': 5},
  ],
};

/// Descriptor for `SiteKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List siteKindDescriptor = $convert.base64Decode(
    'CghTaXRlS2luZBIZChVTSVRFX0tJTkRfVU5TUEVDSUZJRUQQABIMCghIT1NQSVRBTBABEg0KCU'
    'FJRF9QT0lOVBACEgsKB1NIRUxURVIQAxIPCgtXQVRFUl9QT0lOVBAEEhIKDldBUkVIT1VTRV9T'
    'SVRFEAU=');

@$core.Deprecated('Use availabilityDescriptor instead')
const Availability$json = {
  '1': 'Availability',
  '2': [
    {'1': 'AVAILABILITY_UNSPECIFIED', '2': 0},
    {'1': 'OPEN', '2': 1},
    {'1': 'LIMITED', '2': 2},
    {'1': 'FULL', '2': 3},
    {'1': 'CLOSED', '2': 4},
  ],
};

/// Descriptor for `Availability`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List availabilityDescriptor = $convert.base64Decode(
    'CgxBdmFpbGFiaWxpdHkSHAoYQVZBSUxBQklMSVRZX1VOU1BFQ0lGSUVEEAASCAoET1BFThABEg'
    'sKB0xJTUlURUQQAhIICgRGVUxMEAMSCgoGQ0xPU0VEEAQ=');

@$core.Deprecated('Use obstructionKindDescriptor instead')
const ObstructionKind$json = {
  '1': 'ObstructionKind',
  '2': [
    {'1': 'OBSTRUCTION_KIND_UNSPECIFIED', '2': 0},
    {'1': 'BLOCKED', '2': 1},
    {'1': 'FLOODED', '2': 2},
    {'1': 'BRIDGE_OUT', '2': 3},
    {'1': 'ACCIDENT', '2': 4},
    {'1': 'DEBRIS', '2': 5},
  ],
};

/// Descriptor for `ObstructionKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List obstructionKindDescriptor = $convert.base64Decode(
    'Cg9PYnN0cnVjdGlvbktpbmQSIAocT0JTVFJVQ1RJT05fS0lORF9VTlNQRUNJRklFRBAAEgsKB0'
    'JMT0NLRUQQARILCgdGTE9PREVEEAISDgoKQlJJREdFX09VVBADEgwKCEFDQ0lERU5UEAQSCgoG'
    'REVCUklTEAU=');

@$core.Deprecated('Use stageDescriptor instead')
const Stage$json = {
  '1': 'Stage',
  '2': [
    {'1': 'STAGE_UNSPECIFIED', '2': 0},
    {'1': 'PICKED_UP', '2': 1},
    {'1': 'DELIVERED', '2': 2},
    {'1': 'FAILED', '2': 3},
  ],
};

/// Descriptor for `Stage`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List stageDescriptor = $convert.base64Decode(
    'CgVTdGFnZRIVChFTVEFHRV9VTlNQRUNJRklFRBAAEg0KCVBJQ0tFRF9VUBABEg0KCURFTElWRV'
    'JFRBACEgoKBkZBSUxFRBAD');

@$core.Deprecated('Use proposalKindDescriptor instead')
const ProposalKind$json = {
  '1': 'ProposalKind',
  '2': [
    {'1': 'PROPOSAL_KIND_UNSPECIFIED', '2': 0},
    {'1': 'ADD', '2': 1},
    {'1': 'CANCEL', '2': 2},
  ],
};

/// Descriptor for `ProposalKind`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List proposalKindDescriptor = $convert.base64Decode(
    'CgxQcm9wb3NhbEtpbmQSHQoZUFJPUE9TQUxfS0lORF9VTlNQRUNJRklFRBAAEgcKA0FERBABEg'
    'oKBkNBTkNFTBAC');

@$core.Deprecated('Use offerAnswerDescriptor instead')
const OfferAnswer$json = {
  '1': 'OfferAnswer',
  '2': [
    {'1': 'OFFER_ANSWER_UNSPECIFIED', '2': 0},
    {'1': 'ACCEPT', '2': 1},
    {'1': 'REJECT', '2': 2},
    {'1': 'EXPIRED', '2': 3},
  ],
};

/// Descriptor for `OfferAnswer`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List offerAnswerDescriptor = $convert.base64Decode(
    'CgtPZmZlckFuc3dlchIcChhPRkZFUl9BTlNXRVJfVU5TUEVDSUZJRUQQABIKCgZBQ0NFUFQQAR'
    'IKCgZSRUpFQ1QQAhILCgdFWFBJUkVEEAM=');

@$core.Deprecated('Use orderStatusDescriptor instead')
const OrderStatus$json = {
  '1': 'OrderStatus',
  '2': [
    {'1': 'ORDER_STATUS_UNSPECIFIED', '2': 0},
    {'1': 'ACTIVE', '2': 1},
    {'1': 'CANCELLED', '2': 2},
  ],
};

/// Descriptor for `OrderStatus`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List orderStatusDescriptor = $convert.base64Decode(
    'CgtPcmRlclN0YXR1cxIcChhPUkRFUl9TVEFUVVNfVU5TUEVDSUZJRUQQABIKCgZBQ1RJVkUQAR'
    'INCglDQU5DRUxMRUQQAg==');

@$core.Deprecated('Use whyCodeDescriptor instead')
const WhyCode$json = {
  '1': 'WhyCode',
  '2': [
    {'1': 'WHY_UNSPECIFIED', '2': 0},
    {'1': 'FASTEST', '2': 1},
    {'1': 'ONLY_CAPACITY', '2': 2},
    {'1': 'AFTER_REFUSAL', '2': 3},
    {'1': 'UNCHANGED', '2': 4},
    {'1': 'ONLY_AVAILABLE', '2': 5},
    {'1': 'AFTER_EXPIRY', '2': 6},
  ],
};

/// Descriptor for `WhyCode`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List whyCodeDescriptor = $convert.base64Decode(
    'CgdXaHlDb2RlEhMKD1dIWV9VTlNQRUNJRklFRBAAEgsKB0ZBU1RFU1QQARIRCg1PTkxZX0NBUE'
    'FDSVRZEAISEQoNQUZURVJfUkVGVVNBTBADEg0KCVVOQ0hBTkdFRBAEEhIKDk9OTFlfQVZBSUxB'
    'QkxFEAUSEAoMQUZURVJfRVhQSVJZEAY=');

@$core.Deprecated('Use transportDescriptor instead')
const Transport$json = {
  '1': 'Transport',
  '2': [
    {'1': 'TRANSPORT_UNSPECIFIED', '2': 0},
    {'1': 'HTTP', '2': 1},
    {'1': 'NEARBY', '2': 2},
    {'1': 'LAN', '2': 3},
    {'1': 'SIM', '2': 4},
  ],
};

/// Descriptor for `Transport`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List transportDescriptor = $convert.base64Decode(
    'CglUcmFuc3BvcnQSGQoVVFJBTlNQT1JUX1VOU1BFQ0lGSUVEEAASCAoESFRUUBABEgoKBk5FQV'
    'JCWRACEgcKA0xBThADEgcKA1NJTRAE');

@$core.Deprecated('Use codecDescriptor instead')
const Codec$json = {
  '1': 'Codec',
  '2': [
    {'1': 'RAW', '2': 0},
    {'1': 'DEFLATE', '2': 1},
    {'1': 'DEFLATE_DICT', '2': 2},
  ],
};

/// Descriptor for `Codec`. Decode as a `google.protobuf.EnumDescriptorProto`.
final $typed_data.Uint8List codecDescriptor = $convert.base64Decode(
    'CgVDb2RlYxIHCgNSQVcQABILCgdERUZMQVRFEAESEAoMREVGTEFURV9ESUNUEAI=');

@$core.Deprecated('Use signedEventDescriptor instead')
const SignedEvent$json = {
  '1': 'SignedEvent',
  '2': [
    {'1': 'body', '3': 1, '4': 1, '5': 12, '10': 'body'},
    {'1': 'sig', '3': 2, '4': 1, '5': 12, '10': 'sig'},
  ],
};

/// Descriptor for `SignedEvent`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List signedEventDescriptor = $convert.base64Decode(
    'CgtTaWduZWRFdmVudBISCgRib2R5GAEgASgMUgRib2R5EhAKA3NpZxgCIAEoDFIDc2ln');

@$core.Deprecated('Use eventBodyDescriptor instead')
const EventBody$json = {
  '1': 'EventBody',
  '2': [
    {'1': 'author', '3': 1, '4': 1, '5': 12, '10': 'author'},
    {'1': 'seq', '3': 2, '4': 1, '5': 4, '10': 'seq'},
    {'1': 'hlc', '3': 3, '4': 1, '5': 6, '10': 'hlc'},
    {'1': 'ttl_s', '3': 4, '4': 1, '5': 13, '10': 'ttlS'},
    {'1': 'key_grant', '3': 10, '4': 1, '5': 11, '6': '.sztafeta.v1.KeyGrant', '9': 0, '10': 'keyGrant'},
    {'1': 'key_revoked', '3': 11, '4': 1, '5': 11, '6': '.sztafeta.v1.KeyRevoked', '9': 0, '10': 'keyRevoked'},
    {'1': 'site_upsert', '3': 12, '4': 1, '5': 11, '6': '.sztafeta.v1.SiteUpsert', '9': 0, '10': 'siteUpsert'},
    {'1': 'site_status', '3': 13, '4': 1, '5': 11, '6': '.sztafeta.v1.SiteStatusSet', '9': 0, '10': 'siteStatus'},
    {'1': 'need', '3': 14, '4': 1, '5': 11, '6': '.sztafeta.v1.NeedReported', '9': 0, '10': 'need'},
    {'1': 'order', '3': 15, '4': 1, '5': 11, '6': '.sztafeta.v1.OrderSet', '9': 0, '10': 'order'},
    {'1': 'proposal', '3': 17, '4': 1, '5': 11, '6': '.sztafeta.v1.Proposal', '9': 0, '10': 'proposal'},
    {'1': 'proposal_answer', '3': 18, '4': 1, '5': 11, '6': '.sztafeta.v1.ProposalAnswer', '9': 0, '10': 'proposalAnswer'},
    {'1': 'order_progress', '3': 19, '4': 1, '5': 11, '6': '.sztafeta.v1.OrderProgress', '9': 0, '10': 'orderProgress'},
    {'1': 'delivery_confirmed', '3': 20, '4': 1, '5': 11, '6': '.sztafeta.v1.DeliveryConfirmed', '9': 0, '10': 'deliveryConfirmed'},
    {'1': 'obstruction', '3': 21, '4': 1, '5': 11, '6': '.sztafeta.v1.ObstructionObs', '9': 0, '10': 'obstruction'},
    {'1': 'chat', '3': 23, '4': 1, '5': 11, '6': '.sztafeta.v1.ChatMessage', '9': 0, '10': 'chat'},
    {'1': 'announcement', '3': 24, '4': 1, '5': 11, '6': '.sztafeta.v1.Announcement', '9': 0, '10': 'announcement'},
    {'1': 'beacon', '3': 25, '4': 1, '5': 11, '6': '.sztafeta.v1.PositionBeacon', '9': 0, '10': 'beacon'},
    {'1': 'stock_set', '3': 40, '4': 1, '5': 11, '6': '.sztafeta.v1.StockSet', '9': 0, '10': 'stockSet'},
    {'1': 'offer_issued', '3': 41, '4': 1, '5': 11, '6': '.sztafeta.v1.OfferIssued', '9': 0, '10': 'offerIssued'},
    {'1': 'offer_answered', '3': 42, '4': 1, '5': 11, '6': '.sztafeta.v1.OfferAnswered', '9': 0, '10': 'offerAnswered'},
    {'1': 'vehicle_avail', '3': 43, '4': 1, '5': 11, '6': '.sztafeta.v1.VehicleAvailability', '9': 0, '10': 'vehicleAvail'},
  ],
  '8': [
    {'1': 'payload'},
  ],
};

/// Descriptor for `EventBody`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List eventBodyDescriptor = $convert.base64Decode(
    'CglFdmVudEJvZHkSFgoGYXV0aG9yGAEgASgMUgZhdXRob3ISEAoDc2VxGAIgASgEUgNzZXESEA'
    'oDaGxjGAMgASgGUgNobGMSEwoFdHRsX3MYBCABKA1SBHR0bFMSNAoJa2V5X2dyYW50GAogASgL'
    'MhUuc3p0YWZldGEudjEuS2V5R3JhbnRIAFIIa2V5R3JhbnQSOgoLa2V5X3Jldm9rZWQYCyABKA'
    'syFy5zenRhZmV0YS52MS5LZXlSZXZva2VkSABSCmtleVJldm9rZWQSOgoLc2l0ZV91cHNlcnQY'
    'DCABKAsyFy5zenRhZmV0YS52MS5TaXRlVXBzZXJ0SABSCnNpdGVVcHNlcnQSPQoLc2l0ZV9zdG'
    'F0dXMYDSABKAsyGi5zenRhZmV0YS52MS5TaXRlU3RhdHVzU2V0SABSCnNpdGVTdGF0dXMSLwoE'
    'bmVlZBgOIAEoCzIZLnN6dGFmZXRhLnYxLk5lZWRSZXBvcnRlZEgAUgRuZWVkEi0KBW9yZGVyGA'
    '8gASgLMhUuc3p0YWZldGEudjEuT3JkZXJTZXRIAFIFb3JkZXISMwoIcHJvcG9zYWwYESABKAsy'
    'FS5zenRhZmV0YS52MS5Qcm9wb3NhbEgAUghwcm9wb3NhbBJGCg9wcm9wb3NhbF9hbnN3ZXIYEi'
    'ABKAsyGy5zenRhZmV0YS52MS5Qcm9wb3NhbEFuc3dlckgAUg5wcm9wb3NhbEFuc3dlchJDCg5v'
    'cmRlcl9wcm9ncmVzcxgTIAEoCzIaLnN6dGFmZXRhLnYxLk9yZGVyUHJvZ3Jlc3NIAFINb3JkZX'
    'JQcm9ncmVzcxJPChJkZWxpdmVyeV9jb25maXJtZWQYFCABKAsyHi5zenRhZmV0YS52MS5EZWxp'
    'dmVyeUNvbmZpcm1lZEgAUhFkZWxpdmVyeUNvbmZpcm1lZBI/CgtvYnN0cnVjdGlvbhgVIAEoCz'
    'IbLnN6dGFmZXRhLnYxLk9ic3RydWN0aW9uT2JzSABSC29ic3RydWN0aW9uEi4KBGNoYXQYFyAB'
    'KAsyGC5zenRhZmV0YS52MS5DaGF0TWVzc2FnZUgAUgRjaGF0Ej8KDGFubm91bmNlbWVudBgYIA'
    'EoCzIZLnN6dGFmZXRhLnYxLkFubm91bmNlbWVudEgAUgxhbm5vdW5jZW1lbnQSNQoGYmVhY29u'
    'GBkgASgLMhsuc3p0YWZldGEudjEuUG9zaXRpb25CZWFjb25IAFIGYmVhY29uEjQKCXN0b2NrX3'
    'NldBgoIAEoCzIVLnN6dGFmZXRhLnYxLlN0b2NrU2V0SABSCHN0b2NrU2V0Ej0KDG9mZmVyX2lz'
    'c3VlZBgpIAEoCzIYLnN6dGFmZXRhLnYxLk9mZmVySXNzdWVkSABSC29mZmVySXNzdWVkEkMKDm'
    '9mZmVyX2Fuc3dlcmVkGCogASgLMhouc3p0YWZldGEudjEuT2ZmZXJBbnN3ZXJlZEgAUg1vZmZl'
    'ckFuc3dlcmVkEkcKDXZlaGljbGVfYXZhaWwYKyABKAsyIC5zenRhZmV0YS52MS5WZWhpY2xlQX'
    'ZhaWxhYmlsaXR5SABSDHZlaGljbGVBdmFpbEIJCgdwYXlsb2Fk');

@$core.Deprecated('Use keyGrantDescriptor instead')
const KeyGrant$json = {
  '1': 'KeyGrant',
  '2': [
    {'1': 'pubkey', '3': 1, '4': 1, '5': 12, '10': 'pubkey'},
    {'1': 'role', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.Role', '10': 'role'},
    {'1': 'subject_id', '3': 3, '4': 1, '5': 13, '10': 'subjectId'},
    {'1': 'name', '3': 4, '4': 1, '5': 9, '10': 'name'},
  ],
};

/// Descriptor for `KeyGrant`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List keyGrantDescriptor = $convert.base64Decode(
    'CghLZXlHcmFudBIWCgZwdWJrZXkYASABKAxSBnB1YmtleRIlCgRyb2xlGAIgASgOMhEuc3p0YW'
    'ZldGEudjEuUm9sZVIEcm9sZRIdCgpzdWJqZWN0X2lkGAMgASgNUglzdWJqZWN0SWQSEgoEbmFt'
    'ZRgEIAEoCVIEbmFtZQ==');

@$core.Deprecated('Use keyRevokedDescriptor instead')
const KeyRevoked$json = {
  '1': 'KeyRevoked',
  '2': [
    {'1': 'author', '3': 1, '4': 1, '5': 12, '10': 'author'},
    {'1': 'last_valid_seq', '3': 2, '4': 1, '5': 4, '10': 'lastValidSeq'},
  ],
};

/// Descriptor for `KeyRevoked`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List keyRevokedDescriptor = $convert.base64Decode(
    'CgpLZXlSZXZva2VkEhYKBmF1dGhvchgBIAEoDFIGYXV0aG9yEiQKDmxhc3RfdmFsaWRfc2VxGA'
    'IgASgEUgxsYXN0VmFsaWRTZXE=');

@$core.Deprecated('Use siteUpsertDescriptor instead')
const SiteUpsert$json = {
  '1': 'SiteUpsert',
  '2': [
    {'1': 'site_id', '3': 1, '4': 1, '5': 13, '10': 'siteId'},
    {'1': 'kind', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.SiteKind', '10': 'kind'},
    {'1': 'name', '3': 3, '4': 1, '5': 9, '10': 'name'},
    {'1': 'lat_e5', '3': 4, '4': 1, '5': 17, '10': 'latE5'},
    {'1': 'lon_e5', '3': 5, '4': 1, '5': 17, '10': 'lonE5'},
    {'1': 'contact', '3': 6, '4': 1, '5': 9, '10': 'contact'},
  ],
};

/// Descriptor for `SiteUpsert`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List siteUpsertDescriptor = $convert.base64Decode(
    'CgpTaXRlVXBzZXJ0EhcKB3NpdGVfaWQYASABKA1SBnNpdGVJZBIpCgRraW5kGAIgASgOMhUuc3'
    'p0YWZldGEudjEuU2l0ZUtpbmRSBGtpbmQSEgoEbmFtZRgDIAEoCVIEbmFtZRIVCgZsYXRfZTUY'
    'BCABKBFSBWxhdEU1EhUKBmxvbl9lNRgFIAEoEVIFbG9uRTUSGAoHY29udGFjdBgGIAEoCVIHY2'
    '9udGFjdA==');

@$core.Deprecated('Use siteStatusSetDescriptor instead')
const SiteStatusSet$json = {
  '1': 'SiteStatusSet',
  '2': [
    {'1': 'site_id', '3': 1, '4': 1, '5': 13, '10': 'siteId'},
    {'1': 'avail', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.Availability', '10': 'avail'},
    {'1': 'lacking', '3': 3, '4': 3, '5': 14, '6': '.sztafeta.v1.Product', '10': 'lacking'},
    {'1': 'note', '3': 4, '4': 1, '5': 9, '10': 'note'},
    {'1': 'free_places', '3': 5, '4': 1, '5': 13, '9': 0, '10': 'freePlaces', '17': true},
  ],
  '8': [
    {'1': '_free_places'},
  ],
};

/// Descriptor for `SiteStatusSet`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List siteStatusSetDescriptor = $convert.base64Decode(
    'Cg1TaXRlU3RhdHVzU2V0EhcKB3NpdGVfaWQYASABKA1SBnNpdGVJZBIvCgVhdmFpbBgCIAEoDj'
    'IZLnN6dGFmZXRhLnYxLkF2YWlsYWJpbGl0eVIFYXZhaWwSLgoHbGFja2luZxgDIAMoDjIULnN6'
    'dGFmZXRhLnYxLlByb2R1Y3RSB2xhY2tpbmcSEgoEbm90ZRgEIAEoCVIEbm90ZRIkCgtmcmVlX3'
    'BsYWNlcxgFIAEoDUgAUgpmcmVlUGxhY2VziAEBQg4KDF9mcmVlX3BsYWNlcw==');

@$core.Deprecated('Use needReportedDescriptor instead')
const NeedReported$json = {
  '1': 'NeedReported',
  '2': [
    {'1': 'site_id', '3': 1, '4': 1, '5': 13, '10': 'siteId'},
    {'1': 'product', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.Product', '10': 'product'},
    {'1': 'qty', '3': 3, '4': 1, '5': 13, '10': 'qty'},
    {'1': 'lasts_min', '3': 4, '4': 1, '5': 13, '10': 'lastsMin'},
    {'1': 'life_threat', '3': 5, '4': 1, '5': 8, '10': 'lifeThreat'},
    {'1': 'rate_per_h', '3': 6, '4': 1, '5': 13, '10': 'ratePerH'},
    {'1': 'note', '3': 7, '4': 1, '5': 9, '10': 'note'},
    {'1': 'supersedes_seq', '3': 8, '4': 1, '5': 4, '10': 'supersedesSeq'},
  ],
};

/// Descriptor for `NeedReported`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List needReportedDescriptor = $convert.base64Decode(
    'CgxOZWVkUmVwb3J0ZWQSFwoHc2l0ZV9pZBgBIAEoDVIGc2l0ZUlkEi4KB3Byb2R1Y3QYAiABKA'
    '4yFC5zenRhZmV0YS52MS5Qcm9kdWN0Ugdwcm9kdWN0EhAKA3F0eRgDIAEoDVIDcXR5EhsKCWxh'
    'c3RzX21pbhgEIAEoDVIIbGFzdHNNaW4SHwoLbGlmZV90aHJlYXQYBSABKAhSCmxpZmVUaHJlYX'
    'QSHAoKcmF0ZV9wZXJfaBgGIAEoDVIIcmF0ZVBlckgSEgoEbm90ZRgHIAEoCVIEbm90ZRIlCg5z'
    'dXBlcnNlZGVzX3NlcRgIIAEoBFINc3VwZXJzZWRlc1NlcQ==');

@$core.Deprecated('Use orderSetDescriptor instead')
const OrderSet$json = {
  '1': 'OrderSet',
  '2': [
    {'1': 'order_id', '3': 1, '4': 1, '5': 13, '10': 'orderId'},
    {'1': 'version', '3': 2, '4': 1, '5': 13, '10': 'version'},
    {'1': 'status', '3': 3, '4': 1, '5': 14, '6': '.sztafeta.v1.OrderStatus', '10': 'status'},
    {'1': 'need_author', '3': 4, '4': 1, '5': 12, '10': 'needAuthor'},
    {'1': 'need_seq', '3': 5, '4': 1, '5': 4, '10': 'needSeq'},
    {'1': 'product', '3': 6, '4': 1, '5': 14, '6': '.sztafeta.v1.Product', '10': 'product'},
    {'1': 'qty', '3': 7, '4': 1, '5': 13, '10': 'qty'},
    {'1': 'from_site', '3': 8, '4': 1, '5': 13, '10': 'fromSite'},
    {'1': 'to_site', '3': 9, '4': 1, '5': 13, '10': 'toSite'},
    {'1': 'deadline_s', '3': 10, '4': 1, '5': 4, '10': 'deadlineS'},
    {'1': 'critical', '3': 11, '4': 1, '5': 8, '10': 'critical'},
  ],
};

/// Descriptor for `OrderSet`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List orderSetDescriptor = $convert.base64Decode(
    'CghPcmRlclNldBIZCghvcmRlcl9pZBgBIAEoDVIHb3JkZXJJZBIYCgd2ZXJzaW9uGAIgASgNUg'
    'd2ZXJzaW9uEjAKBnN0YXR1cxgDIAEoDjIYLnN6dGFmZXRhLnYxLk9yZGVyU3RhdHVzUgZzdGF0'
    'dXMSHwoLbmVlZF9hdXRob3IYBCABKAxSCm5lZWRBdXRob3ISGQoIbmVlZF9zZXEYBSABKARSB2'
    '5lZWRTZXESLgoHcHJvZHVjdBgGIAEoDjIULnN6dGFmZXRhLnYxLlByb2R1Y3RSB3Byb2R1Y3QS'
    'EAoDcXR5GAcgASgNUgNxdHkSGwoJZnJvbV9zaXRlGAggASgNUghmcm9tU2l0ZRIXCgd0b19zaX'
    'RlGAkgASgNUgZ0b1NpdGUSHQoKZGVhZGxpbmVfcxgKIAEoBFIJZGVhZGxpbmVTEhoKCGNyaXRp'
    'Y2FsGAsgASgIUghjcml0aWNhbA==');

@$core.Deprecated('Use whyDescriptor instead')
const Why$json = {
  '1': 'Why',
  '2': [
    {'1': 'code', '3': 1, '4': 1, '5': 14, '6': '.sztafeta.v1.WhyCode', '10': 'code'},
    {'1': 'alt_vehicle_id', '3': 2, '4': 1, '5': 13, '10': 'altVehicleId'},
    {'1': 'delta_min', '3': 3, '4': 1, '5': 13, '10': 'deltaMin'},
    {'1': 'free_units', '3': 4, '4': 1, '5': 13, '10': 'freeUnits'},
    {'1': 'refused_carrier_id', '3': 5, '4': 1, '5': 13, '10': 'refusedCarrierId'},
    {'1': 'source_site', '3': 6, '4': 1, '5': 13, '10': 'sourceSite'},
    {'1': 'far_source', '3': 7, '4': 1, '5': 8, '10': 'farSource'},
    {'1': 'critical', '3': 8, '4': 1, '5': 8, '10': 'critical'},
  ],
};

/// Descriptor for `Why`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List whyDescriptor = $convert.base64Decode(
    'CgNXaHkSKAoEY29kZRgBIAEoDjIULnN6dGFmZXRhLnYxLldoeUNvZGVSBGNvZGUSJAoOYWx0X3'
    'ZlaGljbGVfaWQYAiABKA1SDGFsdFZlaGljbGVJZBIbCglkZWx0YV9taW4YAyABKA1SCGRlbHRh'
    'TWluEh0KCmZyZWVfdW5pdHMYBCABKA1SCWZyZWVVbml0cxIsChJyZWZ1c2VkX2NhcnJpZXJfaW'
    'QYBSABKA1SEHJlZnVzZWRDYXJyaWVySWQSHwoLc291cmNlX3NpdGUYBiABKA1SCnNvdXJjZVNp'
    'dGUSHQoKZmFyX3NvdXJjZRgHIAEoCFIJZmFyU291cmNlEhoKCGNyaXRpY2FsGAggASgIUghjcm'
    'l0aWNhbA==');

@$core.Deprecated('Use proposalDescriptor instead')
const Proposal$json = {
  '1': 'Proposal',
  '2': [
    {'1': 'proposal_id', '3': 1, '4': 1, '5': 13, '10': 'proposalId'},
    {'1': 'kind', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.ProposalKind', '10': 'kind'},
    {'1': 'order_id', '3': 3, '4': 1, '5': 13, '10': 'orderId'},
    {'1': 'vehicle_id', '3': 4, '4': 1, '5': 13, '10': 'vehicleId'},
    {'1': 'position', '3': 5, '4': 1, '5': 13, '10': 'position'},
    {'1': 'why', '3': 6, '4': 1, '5': 11, '6': '.sztafeta.v1.Why', '10': 'why'},
  ],
};

/// Descriptor for `Proposal`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List proposalDescriptor = $convert.base64Decode(
    'CghQcm9wb3NhbBIfCgtwcm9wb3NhbF9pZBgBIAEoDVIKcHJvcG9zYWxJZBItCgRraW5kGAIgAS'
    'gOMhkuc3p0YWZldGEudjEuUHJvcG9zYWxLaW5kUgRraW5kEhkKCG9yZGVyX2lkGAMgASgNUgdv'
    'cmRlcklkEh0KCnZlaGljbGVfaWQYBCABKA1SCXZlaGljbGVJZBIaCghwb3NpdGlvbhgFIAEoDV'
    'IIcG9zaXRpb24SIgoDd2h5GAYgASgLMhAuc3p0YWZldGEudjEuV2h5UgN3aHk=');

@$core.Deprecated('Use proposalAnswerDescriptor instead')
const ProposalAnswer$json = {
  '1': 'ProposalAnswer',
  '2': [
    {'1': 'proposal_id', '3': 1, '4': 1, '5': 13, '10': 'proposalId'},
    {'1': 'accept', '3': 2, '4': 1, '5': 8, '10': 'accept'},
  ],
};

/// Descriptor for `ProposalAnswer`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List proposalAnswerDescriptor = $convert.base64Decode(
    'Cg5Qcm9wb3NhbEFuc3dlchIfCgtwcm9wb3NhbF9pZBgBIAEoDVIKcHJvcG9zYWxJZBIWCgZhY2'
    'NlcHQYAiABKAhSBmFjY2VwdA==');

@$core.Deprecated('Use orderProgressDescriptor instead')
const OrderProgress$json = {
  '1': 'OrderProgress',
  '2': [
    {'1': 'order_id', '3': 1, '4': 1, '5': 13, '10': 'orderId'},
    {'1': 'stage', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.Stage', '10': 'stage'},
  ],
};

/// Descriptor for `OrderProgress`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List orderProgressDescriptor = $convert.base64Decode(
    'Cg1PcmRlclByb2dyZXNzEhkKCG9yZGVyX2lkGAEgASgNUgdvcmRlcklkEigKBXN0YWdlGAIgAS'
    'gOMhIuc3p0YWZldGEudjEuU3RhZ2VSBXN0YWdl');

@$core.Deprecated('Use deliveryConfirmedDescriptor instead')
const DeliveryConfirmed$json = {
  '1': 'DeliveryConfirmed',
  '2': [
    {'1': 'order_id', '3': 1, '4': 1, '5': 13, '10': 'orderId'},
    {'1': 'qty_received', '3': 2, '4': 1, '5': 13, '10': 'qtyReceived'},
    {'1': 'lasts_min', '3': 3, '4': 1, '5': 13, '10': 'lastsMin'},
  ],
};

/// Descriptor for `DeliveryConfirmed`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List deliveryConfirmedDescriptor = $convert.base64Decode(
    'ChFEZWxpdmVyeUNvbmZpcm1lZBIZCghvcmRlcl9pZBgBIAEoDVIHb3JkZXJJZBIhCgxxdHlfcm'
    'VjZWl2ZWQYAiABKA1SC3F0eVJlY2VpdmVkEhsKCWxhc3RzX21pbhgDIAEoDVIIbGFzdHNNaW4=');

@$core.Deprecated('Use obstructionObsDescriptor instead')
const ObstructionObs$json = {
  '1': 'ObstructionObs',
  '2': [
    {'1': 'edge_id', '3': 1, '4': 1, '5': 13, '10': 'edgeId'},
    {'1': 'kind', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.ObstructionKind', '10': 'kind'},
    {'1': 'passable', '3': 3, '4': 1, '5': 8, '10': 'passable'},
    {'1': 'lat_e5', '3': 4, '4': 1, '5': 17, '10': 'latE5'},
    {'1': 'lon_e5', '3': 5, '4': 1, '5': 17, '10': 'lonE5'},
  ],
};

/// Descriptor for `ObstructionObs`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List obstructionObsDescriptor = $convert.base64Decode(
    'Cg5PYnN0cnVjdGlvbk9icxIXCgdlZGdlX2lkGAEgASgNUgZlZGdlSWQSMAoEa2luZBgCIAEoDj'
    'IcLnN6dGFmZXRhLnYxLk9ic3RydWN0aW9uS2luZFIEa2luZBIaCghwYXNzYWJsZRgDIAEoCFII'
    'cGFzc2FibGUSFQoGbGF0X2U1GAQgASgRUgVsYXRFNRIVCgZsb25fZTUYBSABKBFSBWxvbkU1');

@$core.Deprecated('Use chatMessageDescriptor instead')
const ChatMessage$json = {
  '1': 'ChatMessage',
  '2': [
    {'1': 'to', '3': 1, '4': 1, '5': 12, '10': 'to'},
    {'1': 'text', '3': 2, '4': 1, '5': 9, '10': 'text'},
  ],
};

/// Descriptor for `ChatMessage`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List chatMessageDescriptor = $convert.base64Decode(
    'CgtDaGF0TWVzc2FnZRIOCgJ0bxgBIAEoDFICdG8SEgoEdGV4dBgCIAEoCVIEdGV4dA==');

@$core.Deprecated('Use announcementDescriptor instead')
const Announcement$json = {
  '1': 'Announcement',
  '2': [
    {'1': 'text', '3': 1, '4': 1, '5': 9, '10': 'text'},
    {'1': 'alarm', '3': 2, '4': 1, '5': 8, '10': 'alarm'},
  ],
};

/// Descriptor for `Announcement`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List announcementDescriptor = $convert.base64Decode(
    'CgxBbm5vdW5jZW1lbnQSEgoEdGV4dBgBIAEoCVIEdGV4dBIUCgVhbGFybRgCIAEoCFIFYWxhcm'
    '0=');

@$core.Deprecated('Use positionBeaconDescriptor instead')
const PositionBeacon$json = {
  '1': 'PositionBeacon',
  '2': [
    {'1': 'vehicle_id', '3': 1, '4': 1, '5': 13, '10': 'vehicleId'},
    {'1': 'lat_e5', '3': 2, '4': 1, '5': 17, '10': 'latE5'},
    {'1': 'lon_e5', '3': 3, '4': 1, '5': 17, '10': 'lonE5'},
    {'1': 'battery_pct', '3': 4, '4': 1, '5': 13, '10': 'batteryPct'},
  ],
};

/// Descriptor for `PositionBeacon`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List positionBeaconDescriptor = $convert.base64Decode(
    'Cg5Qb3NpdGlvbkJlYWNvbhIdCgp2ZWhpY2xlX2lkGAEgASgNUgl2ZWhpY2xlSWQSFQoGbGF0X2'
    'U1GAIgASgRUgVsYXRFNRIVCgZsb25fZTUYAyABKBFSBWxvbkU1Eh8KC2JhdHRlcnlfcGN0GAQg'
    'ASgNUgpiYXR0ZXJ5UGN0');

@$core.Deprecated('Use stockSetDescriptor instead')
const StockSet$json = {
  '1': 'StockSet',
  '2': [
    {'1': 'site_id', '3': 1, '4': 1, '5': 13, '10': 'siteId'},
    {'1': 'product', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.Product', '10': 'product'},
    {'1': 'qty', '3': 3, '4': 1, '5': 13, '10': 'qty'},
  ],
};

/// Descriptor for `StockSet`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List stockSetDescriptor = $convert.base64Decode(
    'CghTdG9ja1NldBIXCgdzaXRlX2lkGAEgASgNUgZzaXRlSWQSLgoHcHJvZHVjdBgCIAEoDjIULn'
    'N6dGFmZXRhLnYxLlByb2R1Y3RSB3Byb2R1Y3QSEAoDcXR5GAMgASgNUgNxdHk=');

@$core.Deprecated('Use offerIssuedDescriptor instead')
const OfferIssued$json = {
  '1': 'OfferIssued',
  '2': [
    {'1': 'offer_id', '3': 1, '4': 1, '5': 13, '10': 'offerId'},
    {'1': 'order_id', '3': 2, '4': 1, '5': 13, '10': 'orderId'},
    {'1': 'carrier_id', '3': 3, '4': 1, '5': 13, '10': 'carrierId'},
    {'1': 'vehicle_id', '3': 4, '4': 1, '5': 13, '10': 'vehicleId'},
    {'1': 'from_site', '3': 5, '4': 1, '5': 13, '10': 'fromSite'},
    {'1': 'timeout_s', '3': 6, '4': 1, '5': 13, '10': 'timeoutS'},
  ],
};

/// Descriptor for `OfferIssued`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List offerIssuedDescriptor = $convert.base64Decode(
    'CgtPZmZlcklzc3VlZBIZCghvZmZlcl9pZBgBIAEoDVIHb2ZmZXJJZBIZCghvcmRlcl9pZBgCIA'
    'EoDVIHb3JkZXJJZBIdCgpjYXJyaWVyX2lkGAMgASgNUgljYXJyaWVySWQSHQoKdmVoaWNsZV9p'
    'ZBgEIAEoDVIJdmVoaWNsZUlkEhsKCWZyb21fc2l0ZRgFIAEoDVIIZnJvbVNpdGUSGwoJdGltZW'
    '91dF9zGAYgASgNUgh0aW1lb3V0Uw==');

@$core.Deprecated('Use offerAnsweredDescriptor instead')
const OfferAnswered$json = {
  '1': 'OfferAnswered',
  '2': [
    {'1': 'offer_id', '3': 1, '4': 1, '5': 13, '10': 'offerId'},
    {'1': 'answer', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.OfferAnswer', '10': 'answer'},
  ],
};

/// Descriptor for `OfferAnswered`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List offerAnsweredDescriptor = $convert.base64Decode(
    'Cg1PZmZlckFuc3dlcmVkEhkKCG9mZmVyX2lkGAEgASgNUgdvZmZlcklkEjAKBmFuc3dlchgCIA'
    'EoDjIYLnN6dGFmZXRhLnYxLk9mZmVyQW5zd2VyUgZhbnN3ZXI=');

@$core.Deprecated('Use vehicleAvailabilityDescriptor instead')
const VehicleAvailability$json = {
  '1': 'VehicleAvailability',
  '2': [
    {'1': 'vehicle_id', '3': 1, '4': 1, '5': 13, '10': 'vehicleId'},
    {'1': 'available', '3': 2, '4': 1, '5': 8, '10': 'available'},
  ],
};

/// Descriptor for `VehicleAvailability`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List vehicleAvailabilityDescriptor = $convert.base64Decode(
    'ChNWZWhpY2xlQXZhaWxhYmlsaXR5Eh0KCnZlaGljbGVfaWQYASABKA1SCXZlaGljbGVJZBIcCg'
    'lhdmFpbGFibGUYAiABKAhSCWF2YWlsYWJsZQ==');

@$core.Deprecated('Use haveDescriptor instead')
const Have$json = {
  '1': 'Have',
  '2': [
    {'1': 'authors', '3': 1, '4': 3, '5': 11, '6': '.sztafeta.v1.AuthorRanges', '10': 'authors'},
  ],
};

/// Descriptor for `Have`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List haveDescriptor = $convert.base64Decode(
    'CgRIYXZlEjMKB2F1dGhvcnMYASADKAsyGS5zenRhZmV0YS52MS5BdXRob3JSYW5nZXNSB2F1dG'
    'hvcnM=');

@$core.Deprecated('Use authorRangesDescriptor instead')
const AuthorRanges$json = {
  '1': 'AuthorRanges',
  '2': [
    {'1': 'author', '3': 1, '4': 1, '5': 12, '10': 'author'},
    {'1': 'ranges', '3': 2, '4': 3, '5': 4, '10': 'ranges'},
  ],
};

/// Descriptor for `AuthorRanges`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List authorRangesDescriptor = $convert.base64Decode(
    'CgxBdXRob3JSYW5nZXMSFgoGYXV0aG9yGAEgASgMUgZhdXRob3ISFgoGcmFuZ2VzGAIgAygEUg'
    'ZyYW5nZXM=');

@$core.Deprecated('Use frameDescriptor instead')
const Frame$json = {
  '1': 'Frame',
  '2': [
    {'1': 'hello', '3': 1, '4': 1, '5': 11, '6': '.sztafeta.v1.Hello', '9': 0, '10': 'hello'},
    {'1': 'batch', '3': 2, '4': 1, '5': 11, '6': '.sztafeta.v1.Batch', '9': 0, '10': 'batch'},
    {'1': 'done', '3': 3, '4': 1, '5': 11, '6': '.sztafeta.v1.Done', '9': 0, '10': 'done'},
    {'1': 'have', '3': 4, '4': 1, '5': 11, '6': '.sztafeta.v1.Have', '9': 0, '10': 'have'},
  ],
  '8': [
    {'1': 'kind'},
  ],
};

/// Descriptor for `Frame`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List frameDescriptor = $convert.base64Decode(
    'CgVGcmFtZRIqCgVoZWxsbxgBIAEoCzISLnN6dGFmZXRhLnYxLkhlbGxvSABSBWhlbGxvEioKBW'
    'JhdGNoGAIgASgLMhIuc3p0YWZldGEudjEuQmF0Y2hIAFIFYmF0Y2gSJwoEZG9uZRgDIAEoCzIR'
    'LnN6dGFmZXRhLnYxLkRvbmVIAFIEZG9uZRInCgRoYXZlGAQgASgLMhEuc3p0YWZldGEudjEuSG'
    'F2ZUgAUgRoYXZlQgYKBGtpbmQ=');

@$core.Deprecated('Use helloDescriptor instead')
const Hello$json = {
  '1': 'Hello',
  '2': [
    {'1': 'proto', '3': 1, '4': 1, '5': 13, '10': 'proto'},
    {'1': 'device', '3': 2, '4': 1, '5': 12, '10': 'device'},
    {'1': 'label', '3': 3, '4': 1, '5': 9, '10': 'label'},
    {'1': 'max_bytes', '3': 4, '4': 1, '5': 13, '10': 'maxBytes'},
    {'1': 'have_hash', '3': 5, '4': 1, '5': 12, '10': 'haveHash'},
    {'1': 'known_peer_hash', '3': 6, '4': 1, '5': 12, '10': 'knownPeerHash'},
    {'1': 'dict', '3': 7, '4': 1, '5': 13, '10': 'dict'},
  ],
};

/// Descriptor for `Hello`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List helloDescriptor = $convert.base64Decode(
    'CgVIZWxsbxIUCgVwcm90bxgBIAEoDVIFcHJvdG8SFgoGZGV2aWNlGAIgASgMUgZkZXZpY2USFA'
    'oFbGFiZWwYAyABKAlSBWxhYmVsEhsKCW1heF9ieXRlcxgEIAEoDVIIbWF4Qnl0ZXMSGwoJaGF2'
    'ZV9oYXNoGAUgASgMUghoYXZlSGFzaBImCg9rbm93bl9wZWVyX2hhc2gYBiABKAxSDWtub3duUG'
    'Vlckhhc2gSEgoEZGljdBgHIAEoDVIEZGljdA==');

@$core.Deprecated('Use batchDescriptor instead')
const Batch$json = {
  '1': 'Batch',
  '2': [
    {'1': 'data', '3': 1, '4': 1, '5': 12, '10': 'data'},
    {'1': 'codec', '3': 2, '4': 1, '5': 14, '6': '.sztafeta.v1.Codec', '10': 'codec'},
    {'1': 'dict', '3': 3, '4': 1, '5': 13, '10': 'dict'},
  ],
};

/// Descriptor for `Batch`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List batchDescriptor = $convert.base64Decode(
    'CgVCYXRjaBISCgRkYXRhGAEgASgMUgRkYXRhEigKBWNvZGVjGAIgASgOMhIuc3p0YWZldGEudj'
    'EuQ29kZWNSBWNvZGVjEhIKBGRpY3QYAyABKA1SBGRpY3Q=');

@$core.Deprecated('Use eventListDescriptor instead')
const EventList$json = {
  '1': 'EventList',
  '2': [
    {'1': 'events', '3': 1, '4': 3, '5': 11, '6': '.sztafeta.v1.SignedEvent', '10': 'events'},
  ],
};

/// Descriptor for `EventList`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List eventListDescriptor = $convert.base64Decode(
    'CglFdmVudExpc3QSMAoGZXZlbnRzGAEgAygLMhguc3p0YWZldGEudjEuU2lnbmVkRXZlbnRSBm'
    'V2ZW50cw==');

@$core.Deprecated('Use doneDescriptor instead')
const Done$json = {
  '1': 'Done',
  '2': [
    {'1': 'sent', '3': 1, '4': 1, '5': 13, '10': 'sent'},
    {'1': 'hops', '3': 2, '4': 3, '5': 11, '6': '.sztafeta.v1.HopReport', '10': 'hops'},
  ],
};

/// Descriptor for `Done`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List doneDescriptor = $convert.base64Decode(
    'CgREb25lEhIKBHNlbnQYASABKA1SBHNlbnQSKgoEaG9wcxgCIAMoCzIWLnN6dGFmZXRhLnYxLk'
    'hvcFJlcG9ydFIEaG9wcw==');

@$core.Deprecated('Use syncRequestDescriptor instead')
const SyncRequest$json = {
  '1': 'SyncRequest',
  '2': [
    {'1': 'hello', '3': 1, '4': 1, '5': 11, '6': '.sztafeta.v1.Hello', '10': 'hello'},
    {'1': 'have', '3': 2, '4': 1, '5': 11, '6': '.sztafeta.v1.Have', '10': 'have'},
    {'1': 'batch', '3': 3, '4': 1, '5': 11, '6': '.sztafeta.v1.Batch', '10': 'batch'},
    {'1': 'hops', '3': 4, '4': 3, '5': 11, '6': '.sztafeta.v1.HopReport', '10': 'hops'},
  ],
};

/// Descriptor for `SyncRequest`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List syncRequestDescriptor = $convert.base64Decode(
    'CgtTeW5jUmVxdWVzdBIoCgVoZWxsbxgBIAEoCzISLnN6dGFmZXRhLnYxLkhlbGxvUgVoZWxsbx'
    'IlCgRoYXZlGAIgASgLMhEuc3p0YWZldGEudjEuSGF2ZVIEaGF2ZRIoCgViYXRjaBgDIAEoCzIS'
    'LnN6dGFmZXRhLnYxLkJhdGNoUgViYXRjaBIqCgRob3BzGAQgAygLMhYuc3p0YWZldGEudjEuSG'
    '9wUmVwb3J0UgRob3Bz');

@$core.Deprecated('Use syncResponseDescriptor instead')
const SyncResponse$json = {
  '1': 'SyncResponse',
  '2': [
    {'1': 'have_hash', '3': 1, '4': 1, '5': 12, '10': 'haveHash'},
    {'1': 'have', '3': 2, '4': 1, '5': 11, '6': '.sztafeta.v1.Have', '10': 'have'},
    {'1': 'batch', '3': 3, '4': 1, '5': 11, '6': '.sztafeta.v1.Batch', '10': 'batch'},
    {'1': 'more', '3': 4, '4': 1, '5': 8, '10': 'more'},
    {'1': 'need_have', '3': 5, '4': 1, '5': 8, '10': 'needHave'},
    {'1': 'rejected', '3': 6, '4': 1, '5': 13, '10': 'rejected'},
    {'1': 'server_ms', '3': 7, '4': 1, '5': 6, '10': 'serverMs'},
  ],
};

/// Descriptor for `SyncResponse`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List syncResponseDescriptor = $convert.base64Decode(
    'CgxTeW5jUmVzcG9uc2USGwoJaGF2ZV9oYXNoGAEgASgMUghoYXZlSGFzaBIlCgRoYXZlGAIgAS'
    'gLMhEuc3p0YWZldGEudjEuSGF2ZVIEaGF2ZRIoCgViYXRjaBgDIAEoCzISLnN6dGFmZXRhLnYx'
    'LkJhdGNoUgViYXRjaBISCgRtb3JlGAQgASgIUgRtb3JlEhsKCW5lZWRfaGF2ZRgFIAEoCFIIbm'
    'VlZEhhdmUSGgoIcmVqZWN0ZWQYBiABKA1SCHJlamVjdGVkEhsKCXNlcnZlcl9tcxgHIAEoBlII'
    'c2VydmVyTXM=');

@$core.Deprecated('Use eventKeyDescriptor instead')
const EventKey$json = {
  '1': 'EventKey',
  '2': [
    {'1': 'author', '3': 1, '4': 1, '5': 12, '10': 'author'},
    {'1': 'seq', '3': 2, '4': 1, '5': 4, '10': 'seq'},
  ],
};

/// Descriptor for `EventKey`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List eventKeyDescriptor = $convert.base64Decode(
    'CghFdmVudEtleRIWCgZhdXRob3IYASABKAxSBmF1dGhvchIQCgNzZXEYAiABKARSA3NlcQ==');

@$core.Deprecated('Use hopReportDescriptor instead')
const HopReport$json = {
  '1': 'HopReport',
  '2': [
    {'1': 'from_device', '3': 1, '4': 1, '5': 12, '10': 'fromDevice'},
    {'1': 'to_device', '3': 2, '4': 1, '5': 12, '10': 'toDevice'},
    {'1': 'from_label', '3': 3, '4': 1, '5': 9, '10': 'fromLabel'},
    {'1': 'to_label', '3': 4, '4': 1, '5': 9, '10': 'toLabel'},
    {'1': 'transport', '3': 5, '4': 1, '5': 14, '6': '.sztafeta.v1.Transport', '10': 'transport'},
    {'1': 'bytes', '3': 6, '4': 1, '5': 13, '10': 'bytes'},
    {'1': 'events', '3': 7, '4': 1, '5': 13, '10': 'events'},
    {'1': 'rejected', '3': 8, '4': 1, '5': 13, '10': 'rejected'},
    {'1': 'at_ms', '3': 9, '4': 1, '5': 6, '10': 'atMs'},
    {'1': 'sample', '3': 10, '4': 3, '5': 11, '6': '.sztafeta.v1.EventKey', '10': 'sample'},
    {'1': 'raw_bytes', '3': 11, '4': 1, '5': 13, '10': 'rawBytes'},
  ],
};

/// Descriptor for `HopReport`. Decode as a `google.protobuf.DescriptorProto`.
final $typed_data.Uint8List hopReportDescriptor = $convert.base64Decode(
    'CglIb3BSZXBvcnQSHwoLZnJvbV9kZXZpY2UYASABKAxSCmZyb21EZXZpY2USGwoJdG9fZGV2aW'
    'NlGAIgASgMUgh0b0RldmljZRIdCgpmcm9tX2xhYmVsGAMgASgJUglmcm9tTGFiZWwSGQoIdG9f'
    'bGFiZWwYBCABKAlSB3RvTGFiZWwSNAoJdHJhbnNwb3J0GAUgASgOMhYuc3p0YWZldGEudjEuVH'
    'JhbnNwb3J0Ugl0cmFuc3BvcnQSFAoFYnl0ZXMYBiABKA1SBWJ5dGVzEhYKBmV2ZW50cxgHIAEo'
    'DVIGZXZlbnRzEhoKCHJlamVjdGVkGAggASgNUghyZWplY3RlZBITCgVhdF9tcxgJIAEoBlIEYX'
    'RNcxItCgZzYW1wbGUYCiADKAsyFS5zenRhZmV0YS52MS5FdmVudEtleVIGc2FtcGxlEhsKCXJh'
    'd19ieXRlcxgLIAEoDVIIcmF3Qnl0ZXM=');

