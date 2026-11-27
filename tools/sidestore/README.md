# SideStore + Anisette — entitlements de memória

O app já foi corrigido na raiz (scan em dois andares, detalhe sob demanda,
export em stream). Os entitlements abaixo dão **folga extra** de memória —
não substituem o fix, só aumentam o teto do jetsam.

## Arquivo

`BreakDumper/BreakDumper.entitlements`:

```xml
<key>com.apple.developer.kernel.increased-memory-limit</key>
<true/>
<key>com.apple.developer.kernel.extended-virtual-addressing</key>
<true/>
```

O primeiro é o que importa: sobe o limite de memória por processo antes do
jetsam matar o app. O segundo dá mais espaço de endereçamento virtual.

## SideStore (fluxo com anisette server)

1. Abra **SideStore** → **Settings** → **Anisette Server**.
2. Use o servidor anisette do próprio SideStore (padrão) ou cole uma URL de
   servidor anisette confiável. Toque em **Test Connection / Refresh**.
3. Entre com a **conta Apple Developer** (não conta pessoal gratuita) — o
   entitlement `com.apple.developer.kernel.increased-memory-limit` exige
   conta de desenvolvedor; time pessoal não o concede.
4. Baixe `BreakDumper-unsigned.ipa` da aba **Releases**.
5. Ao adicionar o IPA, abra **Signing Options / Entitlements** e habilite
   **custom entitlements**, apontando para o arquivo
   `BreakDumper.entitlements` deste repositório (ou cole as duas chaves).
6. **Install / Refresh**. O SideStore reassina com o anisette e injeta as
   chaves no `CodeResources`/assinatura.

## Verificação no device

```bash
# via SSH/SHMD ou terminal no jailbreak:
ldid -e /var/containers/Bundle/Application/.../BreakDumper.app/BreakDumper \
  | grep -E 'increased-memory-limit|extended-virtual-addressing'
```

As duas chaves devem aparecer como `true`. Se aparecerem, o entitlement
está ativo e o teto de memória é maior.

## Se o SideStore recusar a assinatura

- Remova `com.apple.developer.kernel.extended-virtual-addressing` e deixe
  só `increased-memory-limit` — alguns perfis não aceitam as duas juntas.
- Confirme que é conta Developer, não Apple ID pessoal.
- Troque o anisette server (o padrão do SideStore costuma ser o mais estável;
  servidores comunitários podem não devolver entitlements de desenvolvedor).
- Como último recurso, reinstale o IPA sem entitlements: o fix de memória do
  app já impede o fechamento na maioria dos devices.
