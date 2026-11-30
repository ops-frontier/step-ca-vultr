# step-ca-vultr

Vultr 上に Smallstep `step-ca` を構築する Terraform コードです。CA は Flatcar Container Linux 上の Docker で動作し、Caddy が環境変数 `FQDN` の値で HTTPS (443/TCP) を受け付け、Let's Encrypt のサーバ証明書を取得・自動更新します。step-ca 自体は内部ポート 9000 で待ち受けます。

## CA の機能

- ACME の HTTP-01 / DNS-01 に対応
- cert-manager 連携には `step-issuer` を使用し、JWK プロビジョナーで証明書を発行
- X.509 (X5C) プロビジョナーで既存の証明書を使った認証・発行に対応。発行範囲は指定した DNS suffix に制限
- `step ca renew` による X.509 証明書の更新
- Vultr 上の CA は Intermediate CA。Root CA の秘密鍵は YubiKey から取り出さずに署名

クライアント証明書の更新は EST ではなく、選択された方針に従い X.509 (X5C) プロビジョナーと `step ca renew` を使用します。

## 必要なもの

- Vultr API キー、利用可能な Vultr リージョンとプラン
- CA の FQDN と DNS を編集する権限。FQDN の A レコードを作成して Vultr の IP アドレスを向けます
- Mac の Homebrew、OpenSSL 3、YubiKey PIV 対応デバイス
- Vultr の iPXE ブートから取得できる、HTTPS で公開された Flatcar bootstrap スクリプト URL
- Terraform 1.6 以降

Flatcar の PXE イメージは起動時に最低 3 GB の RAM が必要です。そのため iPXE による自動構築を選び、Terraform のプラン例は 4 GB RAM にしています。プラン ID はリージョンごとの提供状況を確認して指定してください。

## 事前準備と秘密情報

- `VULTR_API_KEY`: Terraform provider 用の秘密情報。環境変数でのみ渡し、`terraform.tfvars` や Git に保存しないでください。
- `FQDN`, `SERVER_IP`, `ROOT_KEY_URI`, `OPENSSL_MODULES`, `PKCS11_MODULE_PATH`: CA 名、接続先、YubiKey / OpenSSL の設定値。秘密鍵や認証情報ではありません。
- `ssh_public_key`: 公開鍵なので `terraform.tfvars` に設定できます。対応する SSH 秘密鍵は端末内に保管してください。
- `intermediate_ca_key`, `intermediate_ca_password`, `ca.json`: 中間 CA の秘密鍵・パスワード・設定ファイル。`.gitignore` 対象で、サーバーへ安全に転送します。
- `step-issuer` の JWK プロビジョナーパスワード: Kubernetes Secret とパスワードマネージャーに保存します。

## IaC

Flatcar は Vultr の iPXE から起動します。Vultr の仕様により bootstrap スクリプトは公開 URL から取得されます。このスクリプトには SSH 公開鍵と FQDN 以外の秘密情報を含めず、GitHub などの immutable な commit URL を使用してください。Terraform はその URL を iPXE 起動設定に渡し、SSH の送信元を指定 CIDR に制限します。

```sh
cd terraform
cp terraform.tfvars.example terraform.tfvars
# region、plan、FQDN、SSH 公開鍵、SSH 接続元 CIDR、bootstrap URL を編集
export VULTR_API_KEY="..."
terraform init
terraform plan
terraform apply
terraform output
cd ..
```

`terraform output -raw ipv4_address` の値で DNS の A レコードを設定し、反映を確認してから CA の起動に進んでください。TCP 80/443 は ACME と HTTPS 用に公開されます。TCP 22 は `ssh_allowed_ipv4_cidr` の範囲からのみ接続できます。

Flatcar は更新を自動確認し、更新後の再起動を毎日 02:30 から 1 時間の保守時間帯に制限します（Flatcar の既定タイムゾーンは UTC）。Caddy は FQDN の Let's Encrypt 証明書を自動取得・更新します。

## Root CA

YubiKey の PIV スロット 9c に鍵を生成し、OpenSSL の PKCS#11 provider 経由で自己署名 Root CA 証明書を発行します。Root CA の秘密鍵は YubiKey からエクスポートされません。Homebrew の各パッケージ構成によって provider / PKCS#11 module の場所が異なる場合は環境変数を調整してください。

```sh
brew install openssl@3 libp11 yubico-piv-tool ykman
export OPENSSL_MODULES="$(brew --prefix libp11)/lib/ossl-modules"
export PKCS11_MODULE_PATH="$(brew --prefix yubico-piv-tool)/lib/libykcs11.dylib"
export ROOT_KEY_URI='pkcs11:token=YubiKey%20PIV;id=%9c;type=private'

# PIV PIN / PUK / management key を安全な値に変更してから鍵を生成します。
ykman piv access change-pin
ykman piv access change-puk
ykman piv access change-management-key
ykman piv keys generate 9c root-public.pem \
  --algorithm ECCP384 --pin-policy ALWAYS --touch-policy ALWAYS
openssl list -providers -provider pkcs11prov -provider default

yubico-piv-tool -a verify-pin -a request-certificate \
  -s 9c -S "/CN=Private Root CA/" \
  -i root-public.pem -o root_ca.csr

openssl x509 -req \
  -in root_ca.csr \
  -signkey "$ROOT_KEY_URI" \
  -provider pkcs11prov -provider default \
  -set_serial 0x01 -days 3650 -sha384 \
  -extfile pki/root-ca.cnf -extensions v3_root_ca \
  -out root_ca.crt

ykman piv certificates import 9c root_ca.crt
openssl verify -CAfile root_ca.crt root_ca.crt
```

OpenSSL が `pkcs11prov` provider を見つけられない場合は `OPENSSL_MODULES` を provider の配置先に合わせてください。PKCS#11 の token 名や slot ID は `ykman piv info` と PKCS#11 module の情報に合わせて URI を調整します。`pki/root-ca.cnf` の CA 名も必要に応じて変更してください。

Root CA 証明書 `root_ca.crt` はクライアント端末の信頼ストアへ配布・登録します。Root CA の秘密鍵や中間 CA の秘密鍵は配布しないでください。

## Intermediate CA

以下は作業用 Mac で鍵と CSR を作成し、YubiKey 上の Root CA で署名する例です。中間秘密鍵とパスワードはサーバーに安全に転送し、転送確認後に作業用コピーを安全に削除してください。

```sh
export FQDN="ca.example.com"
umask 077
openssl rand -base64 32 > intermediate_ca_password

openssl genpkey -algorithm EC \
  -pkeyopt ec_paramgen_curve:prime256v1 \
  -aes-256-cbc -pass file:./intermediate_ca_password \
  -out intermediate_ca_key

openssl req -new \
  -key intermediate_ca_key \
  -passin file:./intermediate_ca_password \
  -subj "/CN=${FQDN} Intermediate CA" \
  -out intermediate_ca.csr

openssl x509 -req \
  -in intermediate_ca.csr \
  -CA root_ca.crt -CAkey "$ROOT_KEY_URI" \
  -provider pkcs11prov -provider default \
  -CAcreateserial -days 1825 -sha384 \
  -extfile pki/intermediate-ca.ext -extensions v3_intermediate_ca \
  -out intermediate_ca.crt

openssl verify -CAfile root_ca.crt intermediate_ca.crt
```

X5C プロビジョナーは `--dns-suffix` で指定した DNS 名だけを許可するよう設定します。CA の FQDN ではなく、発行したい証明書の DNS suffix を指定してください。

## CA 設定と起動

CA の設定を作成します。DNS suffix の例は `internal.example.com` です。

```sh
python3 scripts/render-ca-config.py \
  --fqdn "$FQDN" \
  --dns-suffix internal.example.com \
  --root root_ca.crt \
  --intermediate intermediate_ca.crt \
  --key intermediate_ca_key \
  --output ca.json
```

サーバー IP を `SERVER_IP` に設定し、証明書、秘密鍵、パスワード、`ca.json` を転送します。

```sh
export SERVER_IP="203.0.113.10"
scp root_ca.crt intermediate_ca.crt intermediate_ca_key intermediate_ca_password ca.json "core@${SERVER_IP}:/home/core/"

ssh "core@${SERVER_IP}" 'sudo mkdir -p /opt/step-ca/step/certs /opt/step-ca/step/secrets /opt/step-ca/step/config /opt/step-ca/step/db'
ssh "core@${SERVER_IP}" 'sudo install -m 0644 /home/core/root_ca.crt /opt/step-ca/step/certs/root_ca.crt &&
  sudo install -m 0644 /home/core/intermediate_ca.crt /opt/step-ca/step/certs/intermediate_ca.crt &&
  sudo install -m 0600 /home/core/intermediate_ca_key /opt/step-ca/step/secrets/intermediate_ca_key &&
  sudo install -m 0600 /home/core/intermediate_ca_password /opt/step-ca/step/secrets/intermediate_ca_password &&
  sudo install -m 0600 /home/core/ca.json /opt/step-ca/step/config/ca.json &&
  sudo chown -R 1000:1000 /opt/step-ca/step &&
  sudo chmod 0644 /opt/step-ca/step/certs/root_ca.crt &&
  sudo rm /home/core/root_ca.crt /home/core/intermediate_ca.crt /home/core/intermediate_ca_key /home/core/intermediate_ca_password /home/core/ca.json'
```

CA 設定に cert-manager 用の JWK プロビジョナーを追加します。プロビジョナーのパスワードは Kubernetes Secret として保管するため、パスワードマネージャーにも保存してください。

```sh
ssh -t "core@${SERVER_IP}" 'sudo docker pull smallstep/step-ca:latest &&
  sudo docker run --rm -it -v /opt/step-ca/step:/home/step smallstep/step-ca \
  step ca provisioner add step-issuer --type JWK --create \
  --ca-config /home/step/config/ca.json'
ssh "core@${SERVER_IP}" 'sudo systemctl enable --now step-ca.service caddy.service'
```

`step-issuer` を Kubernetes に導入し、step-ca の FQDN、Root CA bundle、プロビジョナー名・kid と上記パスワードを設定してください。cert-manager は `StepIssuer` を参照して証明書を発行します。

## ACME と証明書更新

ACME directory URL は `https://${FQDN}/acme/acme/directory` です。HTTP-01 は証明書を要求するホストの port 80 に到達できる必要があります。DNS-01 の DNS レコード操作は ACME クライアント側で行います。

X5C で認証する証明書の発行後は、`step ca renew --daemon certificate.crt certificate.key` などで自動更新できます。発行と更新の対象は設定した DNS suffix に制限されます。Root CA の秘密鍵と中間秘密鍵は別々にバックアップし、Root CA の鍵をサーバーへコピーしないでください。

## 削除

```sh
cd terraform
terraform destroy
cd ..
```

`terraform destroy` は Vultr インスタンスとそのローカルデータを削除します。必要な CA データを事前に別の安全な場所へバックアップしてください。DNS レコードは別途削除します。

## devcontainer / gitignore

`.devcontainer/devcontainer.json` は Codespaces / VS Code Dev Containers 用です。`.gitignore` は Terraform state、秘密鍵、生成済み CA 設定などを除外します。秘密情報が ignore されているだけで Git へ追加してよいわけではありません。

## License

This project is licensed under the [MIT License](./LICENSE).
