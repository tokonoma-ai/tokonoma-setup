# Changelog

## [0.20.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.19.0...v0.20.0) (2026-12-22)


### Features

* **platform:** allow a private-only EKS API endpoint ([#1](https://github.com/tokonoma-ai/tokonoma-setup/issues/1)) ([bcb8b86](https://github.com/tokonoma-ai/tokonoma-setup/commit/bcb8b86cd26c0feb190b81aa82778f383c1fe1ee))

## [0.17.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.16.0...v0.17.0) (2026-12-10)


### ⚠ BREAKING CHANGES

* **platform:** create the attachments bucket only with attachments_enabled ([#106](https://github.com/tokonoma-ai/tokonoma-setup/issues/106))

### Features

* **platform:** create the attachments bucket only with attachments_enabled ([#106](https://github.com/tokonoma-ai/tokonoma-setup/issues/106)) ([5c2563a](https://github.com/tokonoma-ai/tokonoma-setup/commit/5c2563a18736375a6a24aac7b87d0a5cdc65f120))

## [0.16.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.15.0...v0.16.0) (2026-11-10)


### ⚠ BREAKING CHANGES

* **platform:** manage vpc-cni, kube-proxy and coredns as EKS add-ons; default EKS 1.37 ([#103](https://github.com/tokonoma-ai/tokonoma-setup/issues/103))

### Features

* **platform:** manage vpc-cni, kube-proxy and coredns as EKS add-ons; default EKS 1.37 ([#103](https://github.com/tokonoma-ai/tokonoma-setup/issues/103)) ([961064c](https://github.com/tokonoma-ai/tokonoma-setup/commit/961064cb1e642a8cedd13d3c80c635740e7c2db2))

## [0.15.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.14.1...v0.15.0) (2026-11-10)


### ⚠ BREAKING CHANGES

* **platform:** AWS provider 6, Helm/Kubernetes providers 3, EKS v21, VPC v6 ([#101](https://github.com/tokonoma-ai/tokonoma-setup/issues/101))

### Features

* **platform:** AWS provider 6, Helm/Kubernetes providers 3, EKS v21, VPC v6 ([#101](https://github.com/tokonoma-ai/tokonoma-setup/issues/101)) ([7105c51](https://github.com/tokonoma-ai/tokonoma-setup/commit/7105c51cebf206d2d5b30116f62e6862edcf2a2f))

## [0.14.1](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.14.0...v0.14.1) (2026-10-07)


### Bug Fixes

* **aws:** run the destroy-time cleanups before the nodes, NAT and namespace go ([#99](https://github.com/tokonoma-ai/tokonoma-setup/issues/99)) ([7129f8d](https://github.com/tokonoma-ai/tokonoma-setup/commit/7129f8d89c9342fe1475840e85daef562b4e4a83))
* **render:** point the MCP at the customer inventory index, with the inventory schema ([#97](https://github.com/tokonoma-ai/tokonoma-setup/issues/97)) ([794b1d8](https://github.com/tokonoma-ai/tokonoma-setup/commit/794b1d897ae44639bada892cc694ffe7a3dff85f))

## [0.14.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.13.1...v0.14.0) (2026-10-01)


### Features

* **aws:** route Datadog webhooks to the runner through the MCP Ingress ([#96](https://github.com/tokonoma-ai/tokonoma-setup/issues/96)) ([0a742a8](https://github.com/tokonoma-ai/tokonoma-setup/commit/0a742a8e0b5bd7e5731fa78516f5bcb6541b2eed))


### Bug Fixes

* **deploy:** use a private kubeconfig instead of moving the operator's context ([#94](https://github.com/tokonoma-ai/tokonoma-setup/issues/94)) ([c66e5bc](https://github.com/tokonoma-ai/tokonoma-setup/commit/c66e5bcfcfeae841f8c92f28c8f11847d890b99a))

## [0.13.1](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.13.0...v0.13.1) (2026-07-22)


### Bug Fixes

* **aws:** guard null node AZ validation ([#88](https://github.com/tokonoma-ai/tokonoma-setup/issues/88)) ([3b1725f](https://github.com/tokonoma-ai/tokonoma-setup/commit/3b1725f7d2433c5b66ebf2ac24cba8a01cc97002))

## [0.13.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.12.1...v0.13.0) (2026-07-21)


### Features

* **aws:** store Google SAML certs in Kubernetes Secret ([#84](https://github.com/tokonoma-ai/tokonoma-setup/issues/84)) ([3a66ff6](https://github.com/tokonoma-ai/tokonoma-setup/commit/3a66ff63e3571f031fc18ed49325b923d7ff6f1b))

## [0.12.1](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.12.0...v0.12.1) (2026-07-04)


### Bug Fixes

* track the chart 0.2.0 quickwit rename (toko-search-* -&gt; toko-*) ([#82](https://github.com/tokonoma-ai/tokonoma-setup/issues/82)) ([9625360](https://github.com/tokonoma-ai/tokonoma-setup/commit/9625360d8734a068e84665aa8b20cd82f2cda288))

## [0.12.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.11.0...v0.12.0) (2026-07-03)


### Features

* **deploy:** install the all-in-one tokonoma chart, drop the per-component path ([#80](https://github.com/tokonoma-ai/tokonoma-setup/issues/80)) ([be75463](https://github.com/tokonoma-ai/tokonoma-setup/commit/be7546308ec600962248387a31cad14615ef5ce2))

## [0.11.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.10.0...v0.11.0) (2026-06-17)


### Features

* **platform:** pin cluster admins via explicit access entries ([#77](https://github.com/tokonoma-ai/tokonoma-setup/issues/77)) ([23e290d](https://github.com/tokonoma-ai/tokonoma-setup/commit/23e290dbcd43671b2fefb58e0a3ddb7303dfd534))

## [0.10.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.9.0...v0.10.0) (2026-06-17)


### Features

* **aws:** memory attachments bucket + IAM + render integration ([#46](https://github.com/tokonoma-ai/tokonoma-setup/issues/46) phase 3) ([#76](https://github.com/tokonoma-ai/tokonoma-setup/issues/76)) ([1671ac3](https://github.com/tokonoma-ai/tokonoma-setup/commit/1671ac3b3b63309888bab0236d9eb0849bbe4e38))
* destroy works by default + close README onboarding gaps ([#71](https://github.com/tokonoma-ai/tokonoma-setup/issues/71)) ([b537725](https://github.com/tokonoma-ai/tokonoma-setup/commit/b53772501c4b3cb6c6cc475d0ae3da9c591fa8e6))


### Bug Fixes

* exit cleanup script early when cluster has no nodes ([#72](https://github.com/tokonoma-ai/tokonoma-setup/issues/72)) ([84cc73d](https://github.com/tokonoma-ai/tokonoma-setup/commit/84cc73d4338f328940286ecedb690855627ad1c8))

## [0.9.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.8.0...v0.9.0) (2026-05-25)


### Features

* smaller default deploy size for ≤ 500 GB/day ingest ([#68](https://github.com/tokonoma-ai/tokonoma-setup/issues/68)) ([1e25df7](https://github.com/tokonoma-ai/tokonoma-setup/commit/1e25df7e8cba7f28b6a87159e465c2bffced647b))

## [0.8.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.7.0...v0.8.0) (2026-05-20)


### Features

* add --memory-only flag for team-shared memory deployments ([#67](https://github.com/tokonoma-ai/tokonoma-setup/issues/67)) ([deef55f](https://github.com/tokonoma-ai/tokonoma-setup/commit/deef55f664b82eed7b7f7fb392ec0fbc4807e213))
* **otel-collector:** collect 7 more k8s entity types for inventory queries ([#62](https://github.com/tokonoma-ai/tokonoma-setup/issues/62)) ([f8cd50d](https://github.com/tokonoma-ai/tokonoma-setup/commit/f8cd50d11f4b9452457797626a5457b09371113f))
* **quickwit-indexes:** enable phrase queries on logs body via record=position ([#61](https://github.com/tokonoma-ai/tokonoma-setup/issues/61)) ([a16fb81](https://github.com/tokonoma-ai/tokonoma-setup/commit/a16fb81afbbb5bef2cd89e9d798ea063c8274971))


### Bug Fixes

* **otel-collector:** extract log severity from body via regex_parser ([#59](https://github.com/tokonoma-ai/tokonoma-setup/issues/59)) ([f69fa7f](https://github.com/tokonoma-ai/tokonoma-setup/commit/f69fa7fec46cf9dfdadcac65d409779e85db61c2))

## [0.7.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.6.2...v0.7.0) (2026-05-14)


### Features

* **platform:** parameterize Kubernetes namespace ([#57](https://github.com/tokonoma-ai/tokonoma-setup/issues/57)) ([2143e75](https://github.com/tokonoma-ai/tokonoma-setup/commit/2143e75154441e53aaea5a606dd6eab7abb7a956))

## [0.6.2](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.6.1...v0.6.2) (2026-05-13)


### Bug Fixes

* **platform:** allow all pod-to-pod TCP between nodes ([#54](https://github.com/tokonoma-ai/tokonoma-setup/issues/54)) ([50cf1c2](https://github.com/tokonoma-ai/tokonoma-setup/commit/50cf1c2c0bfda3e3bfeefd1419033255955af29e))

## [0.6.1](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.6.0...v0.6.1) (2026-05-12)


### Bug Fixes

* **platform:** disable EC2 detailed monitoring on managed node groups ([#52](https://github.com/tokonoma-ai/tokonoma-setup/issues/52)) ([6bab69a](https://github.com/tokonoma-ai/tokonoma-setup/commit/6bab69a1877b0b49a57351376b1f9ac3b650b9f7))
* **platform:** make terraform destroy clean up cleanly ([#43](https://github.com/tokonoma-ai/tokonoma-setup/issues/43)) ([48c7186](https://github.com/tokonoma-ai/tokonoma-setup/commit/48c718683be1e0d3154caaa68affc1d35a3eb00b))
* **render:** tolerate Terraform 1.15 stdout warnings in --from-tf ([#50](https://github.com/tokonoma-ai/tokonoma-setup/issues/50)) ([11c3c9f](https://github.com/tokonoma-ai/tokonoma-setup/commit/11c3c9f685933998308808a03a501daa175733b6))

## [0.6.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.5.0...v0.6.0) (2026-05-02)


### ⚠ BREAKING CHANGES

* require Terraform, drop OpenTofu fallback ([#38](https://github.com/tokonoma-ai/tokonoma-setup/issues/38))

### Features

* **platform:** add S3 gateway VPC endpoint ([#41](https://github.com/tokonoma-ai/tokonoma-setup/issues/41)) ([aac88dc](https://github.com/tokonoma-ai/tokonoma-setup/commit/aac88dcbaac60bf60f844ce5dc9eee1d718add26))
* require Terraform, drop OpenTofu fallback ([#38](https://github.com/tokonoma-ai/tokonoma-setup/issues/38)) ([b35ac3e](https://github.com/tokonoma-ai/tokonoma-setup/commit/b35ac3ec783b7a2788ce96e3213313c1b46b99e8))

## [0.5.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.4.2...v0.5.0) (2026-04-30)


### Features

* **platform:** disable EKS control-plane CloudWatch logs ([#37](https://github.com/tokonoma-ai/tokonoma-setup/issues/37)) ([9e43a0a](https://github.com/tokonoma-ai/tokonoma-setup/commit/9e43a0a38f6680d4f0e8a00c0edb0d6e5c49a087))


### Bug Fixes

* align bin/render printed commands and BYOC docs with reality ([#35](https://github.com/tokonoma-ai/tokonoma-setup/issues/35)) ([2370175](https://github.com/tokonoma-ai/tokonoma-setup/commit/23701751d130069056eb7b020cd6733507281ca3))

## [0.4.2](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.4.1...v0.4.2) (2026-04-29)


### Bug Fixes

* **monitoring:** use ratio-based WAL alerts against capacity metrics ([#32](https://github.com/tokonoma-ai/tokonoma-setup/issues/32)) ([e1fedd4](https://github.com/tokonoma-ai/tokonoma-setup/commit/e1fedd44945047b93acb6e913a989ce8b1c7e16c))

## [0.4.1](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.4.0...v0.4.1) (2026-04-29)


### Bug Fixes

* ingest-consumer count + PrivateLink NLB-active wait + destroy drain ([#30](https://github.com/tokonoma-ai/tokonoma-setup/issues/30)) ([bb81bd6](https://github.com/tokonoma-ai/tokonoma-setup/commit/bb81bd6b9ce783e76b2d711f50b32fffb2561072))

## [0.4.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.3.0...v0.4.0) (2026-04-27)


### ⚠ BREAKING CHANGES

* **deploy:** split into bin/render (values+commands) + bin/deploy (apply) ([#25](https://github.com/tokonoma-ai/tokonoma-setup/issues/25))

### Features

* **deploy:** split into bin/render (values+commands) + bin/deploy (apply) ([#25](https://github.com/tokonoma-ai/tokonoma-setup/issues/25)) ([13abbc8](https://github.com/tokonoma-ai/tokonoma-setup/commit/13abbc82eb5d6d3928c8a62fe9e93453cd5da8bd))


### Bug Fixes

* **deploy+platform:** unblock long applies, silent overlay failure, OCI auth ([#28](https://github.com/tokonoma-ai/tokonoma-setup/issues/28)) ([a0083e0](https://github.com/tokonoma-ai/tokonoma-setup/commit/a0083e063975f7d354ca0cbd0680bc3c34db755e))
* **docs:** bump BYOC ingest-consumer ref to v0.3.0 ([#23](https://github.com/tokonoma-ai/tokonoma-setup/issues/23)) ([8b448ca](https://github.com/tokonoma-ai/tokonoma-setup/commit/8b448cabd2caff16d6928bcfec849a3a0ec649d4))
* **examples:** expose tf outputs that bin/render --from-tf reads ([#27](https://github.com/tokonoma-ai/tokonoma-setup/issues/27)) ([c532b6e](https://github.com/tokonoma-ai/tokonoma-setup/commit/c532b6ee6831390c414c741bcb17a82b186e951a))

## [0.3.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.2.0...v0.3.0) (2026-04-26)


### ⚠ BREAKING CHANGES

* **platform:** pin toko-mcp chart via root-module variable ([#20](https://github.com/tokonoma-ai/tokonoma-setup/issues/20))

### Features

* **platform:** pin toko-mcp chart via root-module variable ([#20](https://github.com/tokonoma-ai/tokonoma-setup/issues/20)) ([0465ff9](https://github.com/tokonoma-ai/tokonoma-setup/commit/0465ff94ed3f06073d8cc81f97d74ea5ba1125c6))


### Bug Fixes

* **platform:** EBS CSI ordering + scope LBC policy name ([#19](https://github.com/tokonoma-ai/tokonoma-setup/issues/19)) ([703ee6f](https://github.com/tokonoma-ai/tokonoma-setup/commit/703ee6fb64fb68f9b41b8b87a2d86991d4f04825))

## [0.2.0](https://github.com/tokonoma-ai/tokonoma-setup/compare/v0.1.1...v0.2.0) (2026-04-25)


### Features

* **bin:** update-index + create-role-example ([#16](https://github.com/tokonoma-ai/tokonoma-setup/issues/16)) ([abbb559](https://github.com/tokonoma-ai/tokonoma-setup/commit/abbb559aaa103441641895fab6d069010c49e698))
* **deploy:** add --values-overrides-dir for per-cluster Helm overlays ([#15](https://github.com/tokonoma-ai/tokonoma-setup/issues/15)) ([0344f06](https://github.com/tokonoma-ai/tokonoma-setup/commit/0344f06d3eca9cdc5ebe01fbb2d4beae1e42afcb))
* **platform:** make node AMI type and AZ count configurable ([#13](https://github.com/tokonoma-ai/tokonoma-setup/issues/13)) ([e2c4220](https://github.com/tokonoma-ai/tokonoma-setup/commit/e2c4220baa6988c090ab90210b4ad4df1e1adaad))
