# Gestor Financeiro

App pessoal de finanças em uma única página HTML (`index.html`).

## Funcionalidades
- Várias rendas líquidas por usuário (salários, freelas, 13º).
- Despesas fixas com vigência.
- Compras parceladas com cronograma e datas de vencimento.
- Pagamentos parciais em contas, parcelas e agiotas.
- Dívidas com agiotas: juros mensais, pagamento só de juros ou quitação, e plano de quitação por data.
- Tela de entrada com organizações. Cada organização tem usuários com login e senha (PBKDF2). O administrador cadastra e remove usuários.
- Cada usuário tem seus próprios dados dentro da organização.
- Histórico de movimentações, enviado à tabela `movimentacoes_log` no Supabase.

## Como rodar
1. Abra `index.html` no navegador, ou publique a pasta no GitHub Pages.
2. Os dados ficam no `localStorage` do navegador (um conjunto por usuário).
3. Cada movimentação também é enviada ao Supabase. Se o envio falhar (sem internet, por exemplo), ela fica marcada como "Pendente" e é reenviada na próxima abertura ou pelo botão "Sincronizar pendentes".

## Supabase
Crie a tabela com o SQL em `supabase/migrations/20261210000000_movimentacoes_log.sql`.

As constantes `SB.url` e `SB.key` estão no topo do script. A chave usada é a publicável (`sb_publishable_...`), que é feita para uso no navegador.

## Segurança
O app não tem login. Qualquer pessoa com acesso ao arquivo ou à chave publicável consegue ler e gravar o log. Não use para dados que não possam ser vistos por outras pessoas, a menos que se adicione autenticação (Supabase Auth) e políticas de RLS por usuário.

## Instalar no Android
O app é um PWA: pode ser instalado sem passar pela Play Store.

1. Ative o GitHub Pages: *Settings → Pages → Deploy from branch → main / root*.
2. Abra no Chrome do Android: `https://lojamkv-ui.github.io/GestorFinanceiro/`
3. Toque em "Instalar" no aviso da tela, ou em **⋮ → Instalar app** (ou "Adicionar à tela inicial").
4. O app abre em tela cheia, como um aplicativo. Depois da primeira visita, funciona sem internet (o envio ao Supabase fica pendente até a conexão voltar).

Para gerar um APK/AAB para a Play Store, use https://www.pwabuilder.com com a URL acima.

## Organizações e login
- Na primeira abertura, crie uma organização. Quem cria é o administrador.
- O administrador cadastra outros usuários na aba **Usuários**, com login e senha inicial.
- Senhas são guardadas como hash PBKDF2 no navegador. Não há recuperação de senha; quem esquece precisa de outro administrador.
- Organizações, usuários e sessões ficam no Supabase (`supabase/migrations/20261212000000_auth_supabase.sql`). Todo acesso passa pelas funções `entrar`, `criar_organizacao`, `solicitar_acesso`, `listar_membros`, `aprovar_usuario` etc., que verificam a sessão no banco.
- As senhas são guardadas com bcrypt (pgcrypto), dentro do banco.
- As finanças são compartilhadas por organização: todos os membros veem e alteram o mesmo acervo (tabela `financas`), e os totais somam tudo. Cada lançamento guarda quem criou.
- O acervo é gravado no Supabase logo após cada alteração. Ao voltar ao app, ele é recarregado.
- Limitação: a última gravação prevalece. Se dois membros editarem ao mesmo tempo, a alteração de um pode ser sobrescrita pela do outro.
- Usuários migrados do modelo antigo entram com a senha que definirem no primeiro acesso.

## Administração
- O primeiro usuário de cada organização é o administrador.
- **Função agiota:** desativada por padrão. Só o administrador liga ou desliga, em *Usuários → Configurações da organização*. Desligada, a aba Agiotas e as dívidas saem dos cálculos; os dados não são apagados.
- **Redefinir senha:** o administrador define uma nova senha para qualquer outro usuário da organização. As sessões desse usuário são encerradas.
