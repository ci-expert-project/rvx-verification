# Matriz de Rastreabilidade da Verificação do RVX

Guia de referência do plano de verificação do RVX no Verdi Planner. Explica de onde vêm os requisitos, como o plano está organizado, como gerar e ler o relatório de status e o que ainda falta.

Status atualizado em 05/12/2026 (branch `feat/setup-dut`). Versão anterior: 13/11/2026.

---

## 1. Visão geral

A matriz de rastreabilidade liga cada **requisito** à sua **fonte** (spec RISC-V ou documentação do RVX), às **propriedades** que o verificam e ao **status** dessas propriedades.

| Arquivo | Papel | Versionado? |
| :--- | :--- | :--- |
| `synopsys/plan/rvx.hvp` | O plano (a matriz): features, requisitos, ligação com as propriedades | Sim |
| `synopsys/plan/rvx_formal.data` | Status de cada propriedade, gerado a partir do `property_report.rpt` | Não, é gerado |
| `synopsys/plan/rvx_formal_bug4fixed.data` | Idem, para a execução com o Bug 4 excluído (`VCF_ASSUME_BUG4_FIXED=1`) | Não, é gerado |
| `scripts/formal_status_to_hvp.py` | Gera o `.data` e confere a rastreabilidade | Sim |
| `scripts/run_formal.sh` | Roda o VC Formal e chama o script acima no final | Sim |
| `synopsys/plan/urgReport/` | Relatório HTML do plano | Não, é gerado |

O projeto exige ferramentas Synopsys, por isso a matriz usa o **Verdi Planner** (formato `.hvp`).

---

## 2. Fontes de requisitos

Não existe um documento oficial da RISC-V International do tipo "checklist de verificação". Estas são as referências usadas:

| Referência | Para que serve |
| :--- | :--- |
| RISC-V Unprivileged Spec (RV32I) | Semântica de cada instrução |
| RISC-V Privileged Spec, cap. 3 (Machine-Level ISA) | CSRs, traps, interrupções, campos WARL |
| riscv-formal (YosysHQ) | Interface RVFI e checks padrão: `insn_*`, `reg`, `pc_fwd`/`pc_bwd`, `causal`, `liveness`. Serve de modelo de plano formal para cores RISC-V |
| riscv-arch-test / RISCOF (coverpoints `.cgf`) | Cenários por instrução, inspiração para os `cover` |
| Vplans da OpenHW Group (core-v-verif) | Exemplos públicos de plano de verificação de cores RV32 |
| Documentação do RVX | Requisitos de itens custom (fast irqs, barramento, periféricos) |

> Nem todo requisito vem da spec RISC-V. As fast interrupts (`mfie`/`mfip`), o barramento e os periféricos são definidos pelo projeto RVX. Por isso o plano tem o atributo `spec_ref`, que registra a fonte de cada requisito.

---

## 3. Métodos de verificação por módulo

CC e FRV também são verificação **formal**: são apps do VC Formal, assim como o FPV. Muda quem escreve as propriedades.

| App | Você fornece | A ferramenta |
| :--- | :--- | :--- |
| **FPV** (cap. 17 do UG) | SVA escritas à mão | Prova as propriedades |
| **CC** - Connectivity Checking (cap. 13) | CSV de conexões: origem, destino, condição, atraso | Gera e prova uma propriedade por linha |
| **FRV** - Formal Register Verification (cap. 16) | Descrição dos registradores | Gera os checks de reset, RW, RO etc. |
| **FTA** - Formal Testbench Analyzer (cap. 21) | Nada além do ambiente | Injeta falhas no RTL e mostra as que nenhuma asserção detecta |
| **FCA / COI** (cap. 11 e 20) | Nada além do ambiente | Mede a cobertura do design pelas provas |

Regra geral: controle pequeno e cheio de casos de canto vai bem em formal. Datapath longo e sequências temporais extensas (protocolos seriais com divisores de clock) vão melhor em simulação.

| Módulo | Método | Observação |
| :--- | :--- | :--- |
| `rvx_core` | FPV | Já tem o checker `rvx_core_sva.sv` |
| `rvx_bus` | FPV | Candidato clássico: decodificação e mux de resposta, espaço de estados pequeno |
| `rvx_ram` | FPV | Integridade de dados com **endereço simbólico**: uma propriedade cobre todos os endereços |
| `rvx_mtimer` | FPV + FRV | Use propriedades locais. Contadores de 64 bits têm profundidade enorme |
| `rvx_uart`, `rvx_spi` | FRV + sim | Registradores em formal, forma de onda serial em simulação |
| `rvx_gpio` | FRV + FPV | Registradores e lógica dos pinos |
| `rvx` (top) | CC + FPV | CC para conexões (IRQs, barramento), FPV para o mapa de memória |

### Requisitos que surgiram da leitura do `rvx_bus.v`

- **Endereço não mapeado**: o barramento responde com `response = 1` e `read_data = 0`, e a escrita é descartada, sem fault. A spec prevê *access fault*, mas o RVX não implementa (o `access_fault` está comentado no mtimer). É uma decisão de projeto e deve ser documentada.
- **Regiões sobrepostas**: se dois devices casam com o mesmo endereço, vence o de maior índice. Verificar com `$onehot0(device_sel)`.
- **Decodificação com máscara** (`~(size - 1)`): só funciona se `region_size` for potência de 2 e `start_address` estiver alinhado a ela. Vira `assume` no bus e `assert` no top.

---

## 4. Como a matriz foi construída

1. **Inventário (escopo)**: lista do que o DUT realmente implementa, com as escolhas de implementação e a fonte de cada item. O que não existe (PMP, S-mode, `mcountinhibit`) vira N/A justificado. Fontes: `localparam` do RTL e documentação do RVX.
2. **Requisitos atômicos**: cada feature quebrada em frases verificáveis, cada uma com um ID.
3. **Mapeamento**: cada requisito ligado às propriedades `ast_*`/`cov_*` que o verificam.
4. **Status**: preenchido automaticamente a partir do resultado do VC Formal.

---

## 5. Estrutura do plano (`rvx.hvp`)

### Hierarquia

```
rvx
├── core          traps · interrupts · csrs · counters · bus_protocol · x0 · liveness · isa
├── bus           addr_decode · unmapped_access · response_mux
├── ram           data_integrity · write_strobe · handshake
├── mtimer        registers (FRV) · counting · irq
├── uart          registers (FRV) · serial_protocol (sim) · irq
├── spi           registers (FRV) · serial_protocol (sim)
├── gpio          registers (FRV) · pin_logic
└── top           irq_connectivity (CC) · bus_connectivity (CC) · memory_map (FPV)
```

Em 05/12/2026, todos os módulos têm requisitos atômicos: 67 no total (core 40, bus 5, ram 4, mtimer 4, uart 4, spi 4, gpio 2, top 4).

### Atributos e métrica

```systemverilog
attribute string req_id   = "";
attribute string spec_ref = "";
attribute string method   = "";     // formal-FPV, formal-CC, formal-FRV, sim

metric enum {proven, covered, falsified, uncoverable, vacuous, inconclusive} formal;
  aggregator = sum;
  // Verde só se: tem pelo menos uma propriedade aprovada (senão é lacuna)
  // e nenhuma propriedade falhou
  goal = ((formal.proven + formal.covered) > 0) &&
         ((formal.falsified + formal.uncoverable +
           formal.vacuous   + formal.inconclusive) == 0);
endmetric
```

- Asserções e covers estão na **mesma métrica**. Um requisito costuma ter a asserção que prova e o cover que mostra que o cenário é alcançável.
- `vacuous`: asserção `proven` porque o antecedente nunca acontece. Conta como falha.
- `uncoverable`: cover inalcançável, quase sempre sinal de `assume` restritivo demais. Conta como falha.
- A primeira versão da meta não exigia `proven + covered > 0`, e por isso os requisitos **sem propriedade** apareciam verdes. A meta atual os marca em vermelho.

### Exemplo de requisito

```systemverilog
feature CORE_TRAP_005;
  req_id      = "CORE-TRAP-005";
  description = "A instrução que gera exceção não escreve em rd (trap preciso)";
  spec_ref    = "Unpriv. Spec 1.6 (exceptions, traps); Priv. Spec 3.1.15 (mcause)";
  measure formal st;
    source = "ast_no_rd_write_on_exception", "ast_no_rd_write_misaligned_fetch",
             "ast_no_rd_write_illegal", "ast_no_rd_write_misaligned_load";
  endmeasure
endfeature
```

### Convenções

- **Nome da feature** sem hífen (`CORE_TRAP_005`). O ID legível vai em `req_id` (`"CORE-TRAP-005"`).
- **`description`** é um atributo nativo do HVP e não precisa ser declarado. Use-o para escrever o requisito em uma frase.
- **Os atributos são herdados** pelas features filhas. `method` fica na subfeature e só se repete no requisito quando for exceção. `spec_ref` deve ser sobrescrito no requisito com a seção exata.
- **`spec_ref = ""` apaga o valor herdado.** Omita a linha em vez de deixá-la vazia.
- **Requisito sem `measure`** é uma lacuna: ele aparece em vermelho com `formal = 0`. Hoje o `core` não tem lacunas. Ao acrescentar um requisito novo ainda sem propriedade, deixe-o no fim da subfeature, com um comentário indicando que é lacuna.
- **Números de seção da spec** variam entre versões. Confira no PDF adotado e mantenha o nome do registrador entre parênteses, como em `3.1.14 (mepc)`.

### Erros comuns

| Sintoma | Causa |
| :--- | :--- |
| `undefined assignment metodo is used` | Atributo usado com nome diferente do declarado (`metodo` × `method`) |
| `unexpected token: spec_ref` na linha N | Falta `;` na linha **N-1**. O erro aponta para a linha seguinte |
| Requisito sem `spec_ref` no relatório | `spec_ref = ""` sobrescreveu o valor herdado |

---

## 6. Fluxo de uso

### Atualizar o status e gerar o relatório

```bash
./scripts/run_formal.sh                 # roda o formal e gera synopsys/plan/rvx_formal.data
module load vcs/W-2024.09-SP2-3         # carrega o verdi junto
cd synopsys/plan
urg -full64 -plan rvx.hvp -userdata rvx_formal.data -report urgReport
firefox urgReport/dashboard.html &
```

- Para o relatório em texto, acrescente `-format text` e leia `urgReport/hvp.rvx.txt`.
- No Verdi: `verdi -cov -plan rvx.hvp -userdata rvx_formal.data &`
- Modos do `run_formal.sh`: (nenhum) batch, `gui`, `trace <prop> ...`, `coverage` (formal core). Um modo digitado errado, como `coverge`, roda o modo batch sem avisar.
- `FORMAL_DUT=all ./scripts/run_formal.sh` roda a **regressão formal**: todos os módulos com checker, um depois do outro, com uma tabela de resumo no final. É o comando para atualizar a matriz inteira.
- `FORMAL_DUT=rvx_bus ./scripts/run_formal.sh` verifica outro módulo (padrão: `rvx_core`). O `rvx_formal.data` junta os relatórios de todos os módulos já verificados (`property_report.rpt` e `property_report_<módulo>.rpt`).
- Com `VCF_ASSUME_BUG4_FIXED=1 ./scripts/run_formal.sh`, o Bug 4 é excluído por restrição, e os resultados vão para `property_report_bug4fixed.rpt` e `rvx_formal_bug4fixed.data`. O relatório oficial e o `rvx_formal.data` não são alterados.
- Se o formal falhar no meio (licença, erro de sintaxe), o script mostra `ERROR: formal run did not complete`. O relatório da execução anterior é apagado antes de rodar, para nunca ser confundido com um resultado novo.
- O `urg` precisa de interface gráfica só para o `firefox`. Num terminal sem `DISPLAY`, use `-format text` ou a extensão Live Preview do VS Code.

### O que o `formal_status_to_hvp.py` faz

1. Lê a *Property List* do `property_report.rpt` e escreve `nome = status`. As `assume` (`constrained`) ficam de fora.
2. Converte `proven` com a marca `(vacuous)` em `vacuous`.
3. Converte qualquer status desconhecido (ex.: `not_run`) em `inconclusive`, com aviso.
4. Confere a rastreabilidade nos dois sentidos: propriedade citada no plano que não está no relatório, e propriedade no relatório que não está ligada a nenhum requisito.

Uso avulso: `./scripts/formal_status_to_hvp.py [<report.rpt> <saída.data> [<plano.hvp>]]`

### Como ler o relatório HTML

| Página | O que mostra |
| :--- | :--- |
| `dashboard` | Só a raiz (`rvx`), somando tudo |
| `hvp` | Árvore inteira, uma linha por feature e requisito, com contagem por status |
| Página de um requisito (clicar no nome em `hvp`) | Em *Sources*, o status de cada propriedade. Também mostra os atributos e a meta |
| `userdata` | Lista plana das propriedades com o status e a linha do `.data` |
| `asserts` | **Fica vazia**: é para asserções de simulação (`simv.vdb`), não para o formal |

- A cor indica se a **meta** foi atingida e vale para a linha inteira, não para cada coluna.
- **Vermelho com `formal = 0`**: lacuna, falta escrever a propriedade.
- **Vermelho com `falsified > 0`**: existe propriedade e ela falhou, então é caso de triagem (ver [triagem_casos_pendentes.md](triagem_casos_pendentes.md)).
- "Total Coverage Summary" vazio é normal sem `.vdb` de simulação.

---

## 7. Baseline do core antes das correções (05/12/2026)

Os resultados desta seção são o baseline do RTL original antes das correções aplicadas ao fork. Propriedades do `core`: 62 no total (51 asserções e 11 covers), todas ligadas a um requisito. **Nenhum dos 40 requisitos do `core` está sem propriedade.**

| Execução | Proven | Falsified | Covered |
| :--- | :--- | :--- | :--- |
| RTL real | 23 | 28 | 11 |
| Bug 4 excluído (`VCF_ASSUME_BUG4_FIXED=1`) | 38 | 13 | 11 |

Requisitos do `core` no RTL real:

| Situação | Qtd | Requisitos |
| :--- | :--- | :--- |
| Atendido | 17 | TRAP-002, 006, 007 · IRQ-001, 003, 004 · CSR-002, 004 · CNT-001 · BUS-001 a 004 · X0-001 · LIVE-001 · ISA-004, 005 |
| Com falha | 23 | TRAP-001, 003, 004, 005, 008 a 012 · IRQ-002, 005 a 008 · CSR-001, 003 · CNT-002 a 004 · BUS-005 · ISA-001 a 003 |
| Lacuna | 0 | – |

Com o Bug 4 excluído, **13 desses requisitos passam a ser atendidos** (30 no total): TRAP-001, 003, 009 a 012 · IRQ-002, 005, 007, 008 · ISA-001 a 003. Ou seja, a única causa de falha deles é o Bug 4.

Os 10 que continuam com falha e o bug que causa cada um:

| Requisito | Causa |
| :--- | :--- |
| TRAP-005, IRQ-006 | Bug 1: escrita em `rd`/CSR por instrução que gera trap (inclusive interrupções) |
| CNT-002, CNT-004 | Bug 2: `minstret` conta instruções que geram trap |
| TRAP-004, TRAP-008, BUS-005 | Bug 3: `mepc` sobrescrito na entrada do trap (e `mret` para endereço desalinhado) |
| CSR-001 | Bug 5: escrita em CSR somente leitura não gera exceção |
| CNT-003 | Bug 6: `minstret` conta loads e stores duas vezes |
| CSR-003 | Bug 7: acesso a CSR inexistente não gera exceção |

A lista completa de bugs, com contra-exemplos e correções, está na seção 7 de [bug_analysis_misaligned_mepc.md](bug_analysis_misaligned_mepc.md). As análises dos casos de triagem estão em [triagem_casos_pendentes.md](triagem_casos_pendentes.md).

Formal core (`./scripts/run_formal.sh coverage`, 25/11/2026, RTL real): **82,2%** dos bits de flop do DUT (1284 de 1562), contra 21,1% em 13/11. As provas do banco de registradores trouxeram o `integer_file`. Fora do formal core: `csr_mcause*`, `csr_mepc` e `csr_minstret` (as propriedades deles hoje falham), `csr_mtvec` e `csr_utime` (sem propriedade própria).

Para ver a matriz com o Bug 4 excluído:

```bash
cd synopsys/plan
urg -full64 -plan rvx.hvp -userdata rvx_formal_bug4fixed.data -report urgReport_bug4fixed
```

**`rvx_bus`** (`FORMAL_DUT=rvx_bus ./scripts/run_formal.sh`): 7 asserções e 7 covers, **todas provadas e cobertas**. Os 5 requisitos estão atendidos:

| Requisito | Descrição |
| :--- | :--- |
| BUS-DEC-001 | O pedido chega só ao device dono do endereço, e só enquanto o manager pede |
| BUS-DEC-002 | No máximo um device selecionado por vez |
| BUS-DEC-003 | Endereço, dado e strobe repassados sem alteração |
| BUS-UNM-001 | Acesso não mapeado: sem device, resposta no ciclo seguinte com dado 0, sem erro |
| BUS-MUX-001 | Resposta e dado vêm do device selecionado no pedido anterior |

As provas valem para qualquer mapa de endereços válido (tamanho potência de 2, início alinhado, sem sobreposição). Que o mapa do `rvx.v` é válido foi provado no `top` (`memory_map`). Detalhes em [formal_verif.md](formal_verif.md), seção 3.2.

**Todos os módulos** (`FORMAL_DUT=all ./scripts/run_formal.sh`), requisitos no RTL real:

| Módulo | Requisitos | Atendidos | Com falha | Causa das falhas |
| :--- | :--- | :--- | :--- | :--- |
| core | 40 | 40 | 0 | Correções dos Bugs 1 a 7 validadas no fork |
| bus | 5 | 5 | 0 | – |
| ram | 4 | 4 | 0 | – |
| mtimer | 4 | 4 | 0 | Bug 8 corrigido e validado no fork |
| uart | 4 | 4 | 0 | – |
| spi | 4 | 4 | 0 | Bug 9 corrigido e validado no fork |
| gpio | 2 | 2 | 0 | – |
| top | 4 | 4 | 0 | Bug 10 corrigido e validado no fork |
| **Total** | **67** | **67** | **0** | Regressão formal do fork em 14/12/2026 |

Propriedades: 161 (51 do core, 69 dos outros módulos e 41 covers), todas ligadas a um requisito. Detalhes, parâmetros reduzidos e observações de projeto em [formal_verif.md](formal_verif.md), seção 3.3.

---

## 8. Quando o plano está completo

São duas perguntas diferentes.

**A verificação está concluída?** Isso é objetivo e o relatório mostra:

- todo requisito tem pelo menos uma propriedade (nenhum `formal = 0`);
- toda propriedade está ligada a um requisito (aviso do script);
- nenhum *falsified*, *uncoverable*, *vacuous* ou *inconclusive*, ou seja, tudo verde.

**O plano está completo?** Nenhuma ferramenta responde sozinha. Os critérios usuais são:

1. **Cobertura da fonte**: cada seção da spec no escopo e cada linha do inventário aparecem em algum `spec_ref`. O *spec linking* do Verdi Planner (arquivo `rvx.hvp.spc`) mostra os trechos do PDF sem feature ligada.
2. **Nenhuma feature folha vazia.**
3. **Exclusões justificadas** (N/A com motivo).
4. **Revisão** do plano por outra pessoa, contra a spec.

Métricas que indicam requisito faltando: **formal core / COI** (registradores que nenhuma prova usa) e **FTA** (falhas injetadas que nenhuma asserção detecta).

---

## 9. Próximos passos

~~Lacunas do core (TRAP-009 a 012, IRQ-007/008, CSR-002 a 004, CNT-004, ISA-001 a 005)~~: todas ganharam propriedades em 21/11/2026. Para a ISA, foi usado um modelo de referência no próprio checker, em vez de uma porta RVFI.

**Requisitos do core que ainda não estão no plano:**

- Valores de reset: PC, `mstatus.MIE`, `misa`.
- Modo *vectored* e campos WARL do `mtvec`.
- Carry de `mcycleh`/`minstreth`.
- Ausência de X no barramento.

**Outros módulos:** ~~bus, ram, mtimer, uart, spi, gpio e top~~ (feitos em 05/12/2026, com FPV). Falta verificar a recepção da UART e do SPI com sinais arbitrários (hoje só com loopback).

**Bugs:** validar formalmente as correções sugeridas e reportá-las ao projeto do RVX. Quando os Bugs 2 e 6 forem corrigidos, verificar se a leitura do `minstret` com `csrr` interrompe a contagem: hoje esse caso fica escondido pelo Bug 2.

---

## 10. Ferramentas e documentação no CADMICRO

```bash
module load vc_formal/W-2024.09-SP2-5
module load vcs/W-2024.09-SP2-3          # carrega verdi/W-2024.09-SP2-6 junto
```

| Documento | Caminho |
| :--- | :--- |
| VC Formal User Guide | `/tools/synopsys/vc_formal/W-2024.09-SP2-5/doc/vcst/VC_Formal_Docs/VC_Formal_UG.pdf` |
| VC Formal (HTML, com busca) | `.../VC_Formal_Docs/HTML/` |
| VC Formal Quick Reference, Signoff Methodology, Navigator SVA Guide | Mesma pasta do UG |
| Verdi Coverage / Planner (cap. 5) | `/tools/synopsys/verdi/W-2024.09-SP2-6/doc/verdi_coverage.pdf` |
| Tutorial do Planner | `$VERDI_HOME/demo/coverage/quickstart_planner` |

Para abrir um PDF: `evince <caminho> &`

### Tutorial do Planner (comandos testados)

Os scripts originais do tutorial são para 32 bits e usam PLI obsoleto. Use:

```bash
module load vcs/W-2024.09-SP2-3
mkdir -p ~/planner_demo
cp -r $VERDI_HOME/demo/coverage/quickstart_planner/* ~/planner_demo/
chmod -R u+w ~/planner_demo && cd ~/planner_demo
vcs -full64 -sverilog -kdb -debug_access+all -f tr690.vc \
    -cm assert+line+tgl+branch+fsm+cond -l comp.log
./simv -cm assert+line+tgl+branch+fsm+cond -ucli -i vcs_ucli.do -l run.log
verdi -cov -covdir simv.vdb -plan HVP_Example.hvp -userdata HVP_Example.data &
```

O aviso `HVP_INVLD_UD` vem dos dados do próprio tutorial.

### Observações sobre as ferramentas

- `hvp annotate` só aceita plano `.xml` (planilha). Com `.hvp`, o `.data` entra por `-userdata` no `verdi -cov` ou no `urg`.
- O `urg` gera o relatório do plano sem nenhum `.vdb`, só com `-plan` e `-userdata`.
- `save_property_density_results -db_name COI` grava o formal core em VDB, que pode entrar no plano.
- Não foi confirmado se o VC Formal grava o status proven/falsified de cada asserção num VDB que o Planner leia direto. Perguntar no SolvNet ou ao suporte.

---

## 11. Git

O `.gitignore` ignora:

- `vdCov.conf` e `vdCovLog/`: sessão do Verdi (janela, fonte, logs, nome da máquina);
- `synopsys/plan/rvx_formal*.data`: gerados a cada execução do formal, assim como os `property_report*.rpt`;
- `urgReport/`, `novas.rc`, `verdiLog/`: já eram ignorados.

Quem clonar o repositório precisa rodar `./scripts/run_formal.sh` uma vez antes de abrir o plano com status. Se o *spec linking* for usado, o `rvx.hvp.spc` **deve** ser versionado.

O relatório HTML não vai para o GitHub: o GitHub não renderiza HTML, e o `urg` só roda no CADMICRO por causa da licença.

### Atualizar o branch com o `main`

Em 05/12/2026, o `main` continua 10 commits à frente (PR #4 do `joao/verification`), e o branch ainda não foi atualizado. A situação abaixo, verificada em 13/11, foi conferida de novo: o merge continua com conflito só no `scripts/run_all_tests.sh`.

- **`git rebase origin/main`**: não recomendado. Para no primeiro commit com conflito em 4 arquivos (`init.sh`, `run_test.sh`, `scripts/run_all_tests.sh`, `synopsys/tb/rvx_tb.sv`) e provavelmente terá mais rodadas. O branch já está no GitHub, então exigiria `push --force`.
- **`git merge origin/main`**: recomendado. Conflito em um arquivo só (`scripts/run_all_tests.sh`) e push normal.
- O `main` local tem um commit que não está no GitHub (`eac83ed`, já incluído no branch) e está 14 commits atrás. Para alinhar: `git checkout main && git reset --hard origin/main`.
