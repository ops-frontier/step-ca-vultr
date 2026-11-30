# step-ca-vultr
CA局をVultr 上に立てる IaC

## License

This project is licensed under the [MIT License](./LICENSE).

## CA局の要件

- プライベートなサーバ証明書を発行できてブラウザ側にCA局のルート証明書を入れることで利用できること
- ACME の DNS-01, HTTP-01 をサポートしていること
- k8s の cert-maanger から使用できる JWK プロビジョナーをサポートしていること
- EST で運用中のクライアント証明書を更新できること
- Vutr に立てるサーバは Intermediate CA であり、Root CA の署名を受けた鍵を使用すること 
- Root Ca の秘密鍵は Yubikey に保存でき、とりださずに署名できること

## IaC

Vultr に以下の要件を満たすサーバを構築できる Terraform のコードを提供する

- 最小構成（Shared, 1vCPU, 0.5GMemory, 10GSSD) で立てること
- OS には Flatcar Container Linux を使用し、夜間バッチで自動的にバージョンアップすること
- コンテナイメージ smallstep/step-ca を使用して step-ca を動作させ、前節の要件を満たすように構成すること
- step-ca は環境変数 FQDN に保持されている値で https(443/TCP) で Listen すること
- step-ca 自身のサーバ証明書は Lets Encrypt から取得すること
- step-ca 自身のサーバ証明書は自動的に更新されること

## Root CA

MacOS の OpenSSL で Root CA の証明書を発行し、秘密鍵を Yubikey に保存する手順を以下に追記すること

## Intermediate CA

MacOS の OpenSSL で、前節の Root CA の署名を受けたIntermediate の証明書を発行する手順を以下に追記すること

## devcontainer

Github Codespaces 上で実行できるよう、 devconataner.json を追加すること

## gitignore

gitignoreファイルを追加すること

## 事前準備

Git にコミットできないパラメータを保持する環境変数の一覧を以下に追記すること。

Git にコミットできないファイルを準備する手順を以下に追記すること

## 構築と削除

構築と削除の手順を追記すること

