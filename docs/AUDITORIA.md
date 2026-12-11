# Auditoria — Gestor Financeiro

## Corrigido nesta rodada

### Dados que voltavam ao recarregar (crítico)
- Causa: cadastrar renda, despesa fixa, compra, dívida, alterar data de quitação, registrar pagamento e remover só atualizavam a memória e chamavam `render()`. Nada era gravado no acervo.
- Correção: toda alteração chama `salvar()`, que grava local e envia ao Supabase.

### Senha errada tratada como sucesso (médio)
- `entrar` devolve `{erro}` em vez de sucesso quando a senha está errada. O app agora mostra a mensagem.

### Bloqueio de força bruta (segurança)
- 5 senhas erradas seguidas bloqueiam o login daquela organização e usuário por 15 minutos. Acertar a senha zera o contador.

### Sessão expira (segurança)
- Sessões valem 30 dias. Depois disso, o usuário precisa entrar de novo.

### Validação do acervo (estabilidade)
- O servidor rejeita dados que não sejam objeto JSON e acervos acima de 2 MB.

### Envio ao servidor (estabilidade)
- Se a conexão cair, o app tenta de novo a cada 15 segundos.
- O recarregamento não sobrescreve alterações que ainda não foram gravadas.
- Sincronização de logs não roda em paralelo (evita duplicidade).

### Tema
- Seletor claro, escuro ou automático (segue o aparelho), no cabeçalho e no menu do logo.

## Riscos conhecidos (não corrigidos)

- **Última gravação prevalece.** Duas pessoas editando ao mesmo tempo podem sobrescrever uma à outra. A correção definitiva é guardar cada lançamento em linha própria.
- **Função `migrar_dados_locais` aberta** a qualquer chave pública. Ela só cria registros novos, mas pode ser chamada por terceiros. Recomendo revogar o acesso anônimo depois que todos os navegadores migrarem.
- **Tabela `movimentacoes_log` aceita inserções anônimas.** Não há leitura pública, mas qualquer pessoa com a chave pode gravar registros falsos.
- **Senha mínima de 6 caracteres.** Aumentar para 8 exige nova política na tela e no banco.
- **Chave publicável no código.** É pública por natureza; a segurança depende do banco (RLS e funções).

## Como validar
- Cadastrar uma parcela, atualizar a página: ela deve continuar lá.
- Remover uma parcela, atualizar a página: ela não deve voltar.
- Errar a senha cinco vezes: a sexta tentativa deve mostrar o aviso de espera.
