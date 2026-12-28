# Análise de Causa-Raiz: Falhas em Testes de Desvio e Salto Desalinhados (*Instruction Address Misaligned*)

**Data:** 03 de Outubro de 2026 (revisado em 31 de Outubro e em 05 de Dezembro de 2026)  
**Projeto:** Verificação do Núcleo Processador RVX (RISC-V RV32I)  
**Ferramentas:** Synopsys VCS®, Synopsys Verdi®, Synopsys VC Formal®  
**Commit do DUT (RVX):** `7af8290a770e6cb17e49dea75268a582bff5261f`  

> **Revisão (31/10/2026):** a versão original deste documento concluía que o `csr_mepc` era gravado com o PC adiantado em +8 (`0x138` no lugar de `0x130`). **Essa conclusão estava errada.** A verificação formal provou que o `mepc` está correto, e o valor `0x138` observado no Verdi foi escrito pelo próprio *trap handler* do teste (seção 4). As falhas são esperadas pelo projeto do RVX (seção 3). A investigação também encontrou dois *corner cases* reais: a escrita indevida em `rd` durante o trap (seção 5) e a contagem indevida no `minstret` (seção 6).

> **Revisão (05/12/2026):** as provas de `mepc` e `mcause` da seção 4.1 valiam **só para programas sem interrupções**. Até 06/11, o ambiente formal tinha a restrição `asm_no_irq`, que fixava todas as interrupções em 0. Com as interrupções livres (commit `ce4dd15`), essas propriedades passaram a falhar por causa de dois bugs novos: o `mepc` sobrescrito durante a entrada no trap (Bug 3) e a máquina de estados avançando com o core parado (Bug 4). A conclusão sobre os 8 testes `misalign-*` continua válida: eles não usam interrupções, e a assinatura confirma `mepc`, `mcause` e `mtval` corretos (seção 4.2). Também foi confirmada a contagem dupla de load/store no `minstret` (seção 6), e a escrita indevida em `rd` (seção 5) vale também para interrupções e para CSRs. A seção 7 resume todos os bugs encontrados até agora, com a numeração do relatório semanal.

---

## 1. Resumo Executivo

Na suíte de conformidade RISC-V RV32I (54 testes unitários), o RVX passou em **46 testes (85,2%)**. Os **8 testes que falham** são de salto/desvio para endereços desalinhados:

- `misalign-jal-01`
- `misalign2-jalr-01`
- `misalign-beq-01`, `misalign-bge-01`, `misalign-bgeu-01`
- `misalign-blt-01`, `misalign-bltu-01`, `misalign-bne-01`

Conclusões:

1. **As 8 falhas são esperadas.** O RVX não suporta saltos para endereços múltiplos de 2 (isso exige a extensão C). O próprio repositório do RVX lista exatamente esses 8 testes como `expected_to_fail`.
2. **Nos testes `misalign-*`, o tratamento do trap está correto.** `mepc`, `mcause` e `mtval` estão certos na assinatura da simulação, e foram provados pelo formal para programas **sem interrupções**. Com interrupções, o formal encontrou os Bugs 3 e 4 (seção 7).
3. **Há *corner cases* reais, que não causam as falhas:** a instrução que gera o trap ainda escreve no registrador `rd` (Bug 1) e ainda é contada pelo `minstret` (Bug 2). A seção 7 lista os demais bugs encontrados depois.

---

## 2. Descarte da Hipótese da Issue #83 do DUT

Investigou-se se o erro decorria de uma falha conhecida no `mtval` (Issue #83 do repositório do RVX). O RTL atual já trata o caso (`dut/rvx/hardware/rvx_core.v`, linhas 1517–1521):

```verilog
if(take_trap) begin
  if(misaligned_load | misaligned_store)
    csr_mtval <= target_address_adder;
  else if (misaligned_instruction_address)
    csr_mtval <= next_address;
```

A asserção formal `ast_mtval_misaligned_fetch` foi **provada**, e a assinatura da simulação registra `mtval = 0x33a` (seção 4). A Issue #83 está **descartada**.

---

## 3. Limitação de Projeto: o RVX não suporta alvos desalinhados

### 3.1. Evidência no repositório do RVX

O testbench Vivado do RVX (`dut/rvx/hardware/tests/core/vivado/unit_tests.v`) declara:

```verilog
// The tests below are expected to fail because
// RVX does not support misaligned branch/jump instructions
reg [167:0] expected_to_fail [0:7] = {
  "misalign-beq-01.hex",  "misalign-bge-01.hex",
  "misalign-bgeu-01.hex", "misalign-blt-01.hex",
  "misalign-bltu-01.hex", "misalign-bne-01.hex",
  "misalign-jal-01.hex",  "misalign2-jalr-01.hex"
};
```

A lista é **idêntica** às 8 falhas da nossa regressão (`sim/results/regression_report.txt`). Já o `misalign1-jalr-01` passa: o JALR zera o bit 0 do alvo, então um alvo com apenas o bit 0 setado deixa de ser desalinhado.

### 3.2. Por que a assinatura diverge

As assinaturas de referência (`*.reference.hex`) foram geradas em um alvo **com extensão C** (IALIGN = 16), em que saltar para um endereço múltiplo de 2 é válido e **não gera trap**. O RVX é RV32I puro (IALIGN = 32), e a especificação exige que ele gere a exceção *instruction-address-misaligned*, que é o que ele faz.

No `misalign-jal-01`:

| | Referência (com C) | RVX (sem C) |
| :--- | :--- | :--- |
| `JAL x10, 0x33a` em `0x130` | salta para `0x33a` | **trap**, `mcause = 0` |
| Assinatura | `0x0000002b` e nada mais | `0x2a`, `0x8f`, `0x00`, `0x124`, `0x32e` (registro do trap) |

Os 4 últimos valores do RVX são o registro que o *trap handler* do teste faz. A referência não tem esse registro porque, no alvo com C, nenhum trap acontece. A comparação, portanto, nunca pode passar em um núcleo sem C.

---

## 4. O `mepc` está correto: origem do valor `0x138` visto no Verdi

### 4.1. Prova formal

Com o VC Formal (`./scripts/run_formal.sh`, ver [formal_verif.md](formal_verif.md)), as seguintes propriedades foram **provadas** (sem limite de profundidade, com barramento e `halt` livres):

| Propriedade | Status |
| :--- | :--- |
| `ast_mepc_is_faulting_pc`: `mepc` = endereço da instrução que gerou a exceção | **proven** |
| `ast_mepc_misaligned_fetch`: idem, para JAL/JALR/branch desalinhado | **proven** |
| `ast_mcause_misaligned_fetch`: `mcause = 0` | **proven** |
| `ast_mtval_misaligned_fetch`: `mtval` = alvo desalinhado | **proven** |
| `ast_mret_to_mepc`: `mret` retorna para `mepc` | **proven** |

> **Atualização (05/12/2026):** esses resultados são de 31/10, com as interrupções fixas em 0 (`asm_no_irq`). Com as interrupções livres, `ast_mepc_is_faulting_pc`, `ast_mepc_misaligned_fetch` e `ast_mcause_misaligned_fetch` passaram a falhar. Com o Bug 4 excluído por restrição (`VCF_ASSUME_BUG4_FIXED=1`), as duas primeiras e a terceira voltam a ser provadas. As que continuam falhando (`ast_mepc_stable_on_trap_entry`, `ast_mepc_aligned`) são causadas pelo Bug 3. `ast_mtval_misaligned_fetch` e `ast_mret_to_mepc` continuam provadas.

### 4.2. Confirmação na assinatura da simulação

Desmontando o `misalign-jal-01.hex`, o *trap handler* (a partir de `0x54c`) faz:

```text
590:  csrrs x7,mepc,x0       # lê mepc
594:  auipc x28,0x0          # x28 = 0x00c (início do código do teste)
59c:  sub   x29,x7,x28
5a0:  sw    x29,8(x6)        # assinatura: mepc - 0x00c
5a4:  andi  x29,x7,2
5a8:  sub   x7,x7,x29
5ac:  addi  x7,x7,8
5b0:  csrrw x0,mepc,x7       # *** handler REESCREVE mepc = mepc + 8 ***
...
660:  mret
```

Na assinatura do RVX:

| Palavra | Valor | Interpretação |
| :--- | :--- | :--- |
| 2 | `0x00` | `mcause = 0` ✅ |
| 3 | `0x124` | `mepc − 0x00c = 0x124` → **`mepc = 0x130`** ✅ (endereço do `JAL`) |
| 4 | `0x32e` | `mtval − 0x00c = 0x32e` → **`mtval = 0x33a`** ✅ |

O hardware gravou `mepc = 0x130`. O valor **`0x138`** observado no Verdi é o que o **próprio handler escreve** em `0x5b0` (`mepc + 8`), para pular o `JAL` e o `nop` seguinte e retomar em `0x138`. Isso é comportamento intencional do teste, não um descompasso de pipeline.

A proposta de correção da versão original (capturar outro PC no `mepc`) **não deve ser aplicada**.

---

## 5. Corner Case Real: escrita em `rd` durante o trap

A verificação formal falsificou (contra-exemplo com 3 ciclos). As asserções consideram apenas escritas em `rd ≠ x0`, porque `x0` é fixo em zero e escrever nele não tem efeito:

| Propriedade | Status | Contra-exemplo |
| :--- | :--- | :--- |
| `ast_no_rd_write_misaligned_fetch`: JAL/JALR desalinhado não escreve `rd` | **falsified** | `0x0020046f` = `JAL x8, +2` escreve em `x8` |
| `ast_no_rd_write_illegal`: instrução ilegal não escreve `rd` | **falsified** | `0x00004867` = JALR ilegal (`funct3 = 100`) escreve em `x16` |
| `ast_no_rd_write_misaligned_load`: load desalinhado não escreve `rd` | proven | – |

O load desalinhado é tratado corretamente porque `load_request` já é bloqueado por `~take_trap` (`rvx_core.v:556`). A mesma proteção falta na escrita do banco de registradores.

A simulação também mostra isso. No `misalign-jal-01`, a primeira palavra da assinatura é `x10 − 0x10c = 0x2a`, ou seja, `x10 = 0x136 = 0x134 ^ 2`. O valor `0x134` (PC + 4) só pode ter vindo do `JAL x10` que **gerou o trap**. Pela especificação, uma instrução que gera exceção não altera nenhum estado arquitetural, e o `x10` deveria manter o valor anterior.

**Causa:** o *write enable* do banco de registradores não é bloqueado por `take_trap` (`rvx_core.v:1051`):

```verilog
assign integer_file_write_enable =
  integer_file_write_request & !flush & !load_pending;
```

**Sugestão de correção** (a validar com as asserções acima):

```verilog
assign integer_file_write_enable =
  integer_file_write_request & !flush & !load_pending & !take_trap;
```

Esse problema **não** é a causa das 8 falhas: mesmo corrigido, a assinatura continuaria diferente da referência (seção 3.2). Ele é um achado independente, compatível com a observação de que o IP prioriza simplicidade e eficiência para sistemas embarcados e deixa alguns *corner cases* sem tratamento.

**Atualização (05/12/2026): o problema também ocorre em interrupções e na escrita de CSRs.** Quando uma interrupção é tomada, o `mepc` aponta para a instrução interrompida, ou seja, ela é tratada como não executada e será reexecutada depois do `mret`. Mesmo assim, ela escreve em `rd` e nos CSRs:

| Propriedade | Status | Contra-exemplo |
| :--- | :--- | :--- |
| `ast_irq_no_double_execution`: instrução que já escreveu `rd` não é reexecutada | **falsified** (7 ciclos) | `csrrwi x16, mip, 8` é interrompida, escreve em `x16` e é reexecutada após o `mret` |
| `ast_irq_no_double_csr_write`: instrução que já alterou um CSR não é reexecutada | **falsified** (7 ciclos) | `csrrsi x6, mscratch, 6` é interrompida, altera o `mscratch` e é reexecutada: na segunda vez, `x6` recebe o valor já alterado |

A consequência é a execução dupla de instruções interrompidas: um `addi x1, x1, 1` interrompido soma 2. A correção precisa bloquear também a escrita de CSR (`rvx_core.v:1210`, `csr_file_write_enable = csr_file_write_request & !flush`):

```verilog
assign integer_file_write_enable =
  integer_file_write_request & !flush & !load_pending & !take_trap;

assign csr_file_write_enable =
  csr_file_write_request & !flush & !take_trap;
```

---

## 6. Corner Case Real: `minstret` conta instruções que geram trap

O `minstret` (*Machine Instructions Retired*) deve contar apenas instruções concluídas. Pela especificação privilegiada, instruções que geram exceção síncrona, incluindo `ecall` e `ebreak`, não são consideradas *retired*.

| Propriedade | Status | Contra-exemplo |
| :--- | :--- | :--- |
| `ast_minstret_no_count_on_trap`: `minstret` não muda no ciclo seguinte a um trap | **falsified** (4 ciclos) | `0x00044073` = SYSTEM ilegal (`funct3 = 100`, `rd = x0`): `minstret` passa de 0 para 1 |

**Causa:** o contador incrementa em todo ciclo habilitado no estado `STATE_OPERATING`, sem considerar `take_trap` (`rvx_core.v:1369-1370`):

```verilog
if (current_state == STATE_OPERATING)
  csr_minstret <= csr_minstret + 1;
```

**Sugestão de correção** (a validar com a asserção acima):

```verilog
if (current_state == STATE_OPERATING && !take_trap)
  csr_minstret <= csr_minstret + 1;
```

O contra-exemplo usa uma instrução com `rd = x0`, que não escreve registrador. Por isso esse problema é **independente** do da seção 5, embora tenha a mesma raiz: os efeitos colaterais da instrução não são cancelados quando ocorre o trap. O impacto é de métrica: o CPI calculado como `mcycle / minstret` fica menor que o real. Isso é relevante para este projeto, que pretende comparar desempenho entre RVX, RVX-GTMR e RVX-DTMR.

**Atualização (05/12/2026): confirmada a contagem dupla de load/store (Bug 6).** A asserção `ast_minstret_no_count_while_waiting` foi falsificada com `sb x0, 0(x0)`: loads e stores ocupam dois ciclos com `clock_enable` ativo (requisição e commit), e o contador incrementa nos dois. A análise completa está em [triagem_casos_pendentes.md](triagem_casos_pendentes.md) (Caso 2). A correção que resolve os Bugs 2 e 6 juntos é:

```verilog
if (current_state == STATE_OPERATING && !load_pending && !store_pending && !take_trap)
  csr_minstret <= csr_minstret + 1;
```

---

## 7. Bugs encontrados até 05/12/2026

Numeração do relatório semanal (Bugs 8 a 10: periféricos e top, a confirmar no relatório). As análises dos Bugs 5, 6 e 7 estão em [triagem_casos_pendentes.md](triagem_casos_pendentes.md).

| # | Bug | Propriedades que detectam | Correção sugerida |
| :--- | :--- | :--- | :--- |
| 1 | A instrução que gera trap (exceção **ou interrupção**) ainda escreve em `rd` e nos CSRs | `ast_no_rd_write_*`, `ast_irq_no_double_execution`, `ast_irq_no_double_csr_write` | `& !take_trap` no `integer_file_write_enable` e no `csr_file_write_enable` |
| 2 | O `minstret` conta instruções que geram trap | `ast_minstret_no_count_on_trap`, `ast_minstret_counts_retired` | contar só instruções concluídas (seção 6) |
| 3 | O `mepc` é sobrescrito durante a entrada no trap, se houver interrupção pendente no `TRAP_TAKEN` (o `MIE` só é zerado no fim desse ciclo). O `mret` volta para o endereço errado, inclusive desalinhado | `ast_mepc_stable_on_trap_entry`, `ast_mepc_aligned`, `ast_bus_word_aligned` | gravar o `mepc` só quando `current_state == STATE_OPERATING` |
| 4 | A máquina de estados avança com `clock_enable \| interrupt_pending`: com o core parado e interrupção pendente, as ações do trap são puladas e o core executa em endereço desalinhado | `ast_mcause_*`, `ast_irq_*`, `ast_isa_*`, `ast_mepc_is_faulting_pc`, `ast_bus_word_aligned` | avançar o estado só com `clock_enable` |
| 5 | Escrita em CSR somente leitura não gera exceção | `ast_ro_csr_write_illegal` | marcar como ilegal: CSR com `[11:10] = 11` **e** instrução que escreve |
| 6 | O `minstret` conta loads e stores duas vezes | `ast_minstret_no_count_while_waiting` | contar só no commit (seção 6) |
| 7 | Acesso (leitura ou escrita) a CSR inexistente não gera exceção | `ast_csr_nonexistent_illegal` | mesma lógica do Bug 5, verificando se o CSR existe |
| 8 | `rvx_mtimer`: com o timer parado (`CR.EN = 0`), escrever `MTIMEH` incrementa a metade baixa do `mtime`, e escrever `MTIMEL` propaga carry para a alta | `ast_mtimer_stopped_write_high`, `_write_low`, `ast_mtimer_mtime`, `ast_mtimer_irq`, `ast_mtimer_read` | usar `mtime + 1` só com `cr_en`; com o timer parado, manter a outra metade |
| 9 | `rvx_spi`: escrever `CPOL`/`CPHA` com o SPI parado corrompe o byte recebido (`rx_reg` usa o clock derivado `clk_edge`, que gera borda falsa) | `ast_spi_rx_loopback` | amostrar o `poci` no clock do sistema, numa borda calculada pela máquina de estados, em vez de usar `clk_edge` como clock |
| 10 | `rvx` (top): CSRs `time`/`timeh` sempre leem 0, porque o `real_time_clock` do core está ligado em `64'b0` em vez do `mtime` | `ast_top_time_is_mtime` | ligar o `mtime` do `rvx_mtimer` ao `real_time_clock` do core |

**Atualização do fork (14/12/2026):** os Bugs 1–10 foram corrigidos em `dut/rvx-fork` e passaram na regressão formal de todos os módulos: 120 assertions provadas, 41 covers alcançados e nenhum resultado falsified, vacuous, uncoverable ou inconclusive. O `rvx_mtimer` agora congela corretamente a metade não escrita quando desabilitado; o SPI amostra `poci` no clock do sistema em bordas de amostragem válidas; e o top conecta o `mtime` ao `real_time_clock`. A checagem de interrupção para escrita em `rd`, antes vacuosa após a correção do trap, agora verifica a supressão da escrita e o replay da instrução.

**Baseline do formal no RTL original, antes das correções do fork (51 asserções e 11 covers):**

| Execução | Proven | Falsified | Covered |
| :--- | :--- | :--- | :--- |
| RTL real | 23 | 28 | 11 |
| Bug 4 excluído por restrição | 38 | 13 | 11 |

Com o Bug 4 excluído, passam a ser provados: o `mcause` de todas as exceções e interrupções (incluindo a prioridade), toda a semântica RV32I verificada (ALU, LUI, AUIPC, branches, JAL/JALR, loads, stores, banco de registradores) e o `mepc` em exceções. As 13 falhas que restam são explicadas pelos Bugs 1, 2, 3, 5, 6 e 7.

---

## 8. Conclusão

- As 8 falhas `misalign-*` **são esperadas**: o RVX não implementa a extensão C, e as assinaturas de referência assumem IALIGN = 16. A regressão está **54/54 dentro do esperado** pelo projeto do RVX.
- Nos testes `misalign-*`, que não usam interrupções, o trap (`mepc`, `mcause`, `mtval`, desvio para `mtvec` e `mret`) funciona corretamente. A hipótese original de `mepc` adiantado em +8 está **descartada**.
- A verificação formal encontrou **10 bugs** (seção 7): 7 no core e 3 nos periféricos e no top. No core, os Bugs 1 e 2 aparecem nos próprios testes `misalign-*`, e os demais exigem interrupções, `halt`, latência variável de memória ou instruções de CSR que a regressão de simulação não exercita.

**Próximos passos:**

1. ~~Marcar os 8 testes como `expected_to_fail` no `scripts/run_all_tests.sh`~~ (feito: aparecem como `XFAIL`, e a regressão fica com `Passed: 46 | Failed: 0 | XFail: 8`).
2. ~~Escrever uma asserção para verificar a hipótese de contagem dupla do `minstret` em load/store~~ (feito: confirmada como Bug 6).
3. ~~Validar formalmente as correções sugeridas para os Bugs 1–10~~ (feito em 14/12/2026 no fork: 120 asserções provadas, 41 coberturas alcançadas, sem falhas ou propriedades vacuosas).
4. ~~Verificar a leitura do `minstret` com `csrr`~~ (corrigida em `csr_file_write_enable` com `csr_is_write`; coberta pela regressão formal).
5. Abrir issue/PR no repositório do RVX com as correções validadas.
