# Verificação Formal de Propriedades (SVA) — VC Formal

Este documento descreve como executar a verificação formal de propriedades (FPV) do núcleo **RVX** (`rvx_core`) com o **VC Formal** da Synopsys (`vc_static_shell`).

---

## 1. Visão Geral

Diferente do Formality (equivalência lógica RTL × netlist), o **VC Formal FPV** prova matematicamente que as asserções SVA (`assert property`) valem para **qualquer sequência de estímulos** nas entradas do bloco, sem vetores de teste.

No `rvx_core`, isso significa que o barramento (`read_data`, `read_response`, `write_response`), `halt` e as entradas de interrupção ficam livres: a ferramenta explora qualquer programa, qualquer latência de memória e qualquer momento de chegada de interrupção.

---

## 2. Estrutura de Arquivos

```text
rvx-verification/
├── dut/rvx/hardware/                # RTL do RVX (submódulo, não é alterado)
└── synopsys/formal/
    ├── rvx_core_sva.sv              # Checker SVA + bind em rvx_core
    ├── rvx_core_formal.f            # Filelist do rvx_core (RTL + SVA)
    ├── rvx_bus_sva.sv               # Checker SVA + bind em rvx_bus
    ├── rvx_bus_formal.f             # Filelist do rvx_bus (RTL + SVA + NUM_DEVICES = 5)
    ├── rvx_ram_sva.sv / _formal.f   # RAM (MEMORY_SIZE = 64 no formal)
    ├── rvx_mtimer_sva.sv / _formal.f
    ├── rvx_gpio_sva.sv / _formal.f  # GPIO (GPIO_WIDTH = 8 no formal)
    ├── rvx_uart_sva.sv / _formal.f  # UART (4 ciclos por bit no formal)
    ├── rvx_spi_sva.sv / _formal.f   # SPI (2 chip selects no formal)
    ├── rvx_sva.sv / rvx_formal.f    # Top: conectividade e mapa (MEMORY_SIZE = 64)
    └── run_vc_formal.tcl            # Script do VC Formal (qualquer módulo)
```

Cada checker é ligado ao seu módulo via `bind <módulo> <módulo>_sva u_<módulo>_sva (.*);`, então ele enxerga sinais internos (`take_trap`, `csr_mepc`, ...) sem modificar o RTL do DUT. Para verificar um módulo novo, basta criar o `<módulo>_sva.sv` com esse `bind` e o `<módulo>_formal.f`.

O testbench de simulação (`synopsys/tb/*.sv`) **não** entra no fluxo formal: ele contém `initial`, atrasos e modelos de memória que não são sintetizáveis.

---

## 3. Propriedades Implementadas

O checker no baseline de 14/12/2026 tinha **51 asserções e 11 covers**. Esta revisão acrescenta a verificação do adiamento de interrupções durante o commit de load/store e a leitura dos CSRs `mhpm*` como zero; esses resultados precisam ser atualizados após uma nova execução formal. Cada propriedade está ligada a um requisito da matriz de rastreabilidade ([matriz_rastreabilidade.md](matriz_rastreabilidade.md), plano `synopsys/plan/rvx.hvp`).

| Área | Propriedades | O que verificam |
| :--- | :--- | :--- |
| Exceções: `mepc` | `ast_mepc_is_faulting_pc`, `_misaligned_fetch`, `_aligned`, `_stable_on_trap_entry` | `mepc` = endereço da instrução que gerou a exceção, alinhado, e estável na entrada do trap |
| Exceções: `mcause`/`mtval` | `ast_mcause_ecall`, `_ebreak`, `_illegal`, `_misaligned_fetch`, `_misaligned_load`, `_misaligned_store`; `ast_mtval_misaligned_fetch`, `_load_store` | código de cada causa e endereço da falha |
| Trap preciso | `ast_no_rd_write_on_exception`, `_misaligned_fetch`, `_illegal`, `_misaligned_load` | a instrução que gera exceção não escreve em `rd` |
| Fluxo de controle | `ast_pc_to_trap_vector`, `ast_mret_to_mepc` | desvio para o `mtvec` e retorno do `mret` |
| Interrupções | `ast_irq_requires_enable`, `ast_irq_mcause_flag`, `ast_irq_mcause_code`, `ast_trap_entry_mstatus`, `ast_mret_mstatus`, `ast_irq_replays_load_store`, `ast_irq_no_double_execution`, `ast_irq_no_double_csr_write`, `ast_irq_deferred_on_mem_commit` | habilitação, código e prioridade, `MIE`/`MPIE`, reexecução correta da instrução interrompida e adiamento no commit |
| CSRs | `ast_ro_csr_write_illegal`, `ast_csr_nonexistent_illegal`, `ast_mhpm_csr_read_zero`, `ast_csr_mscratch_write`, `ast_csr_read_old_value`, `ast_mscratch_stable` | exceções de acesso, leitura zero da faixa `mhpm*`, semântica de CSRRW/S/C, `mscratch` |
| Contadores | `ast_mcycle_increments`, `ast_minstret_no_count_on_trap`, `ast_minstret_no_count_while_waiting`, `ast_minstret_counts_retired` | `mcycle` +1 por ciclo; `minstret` +1 por instrução concluída |
| ISA RV32I | `ast_isa_alu_result`, `_link_address`, `_branch_target`, `_jump_target`, `_store_access`, `_load_result`, `_regfile_rs1`, `_regfile_rs2` | modelo de referência: resultado de ALU/LUI/AUIPC, alvos de saltos, lanes de load/store, banco de registradores |
| Barramento | `ast_bus_no_read_and_write`, `_read_hold`, `_write_hold`, `_write_strobe`, `_word_aligned` | protocolo request/response e alinhamento dos acessos com efeito |
| `x0` e liveness | `ast_x0_rs1_zero`, `_rs2_zero`, `ast_live_progress` | `x0` = 0; ausência de deadlock |
| Covers | `cov_*` | cada cenário importante é alcançável (evitam prova vazia) |

Técnicas usadas no checker:

- **`exec_pc`**: endereço da instrução em execução, mantido pelo próprio checker (o endereço buscado no último ciclo habilitado). Os ciclos de *commit* de load/store ficam de fora, porque neles o núcleo repete a instrução anterior.
- **Modelo de referência da ISA**: as propriedades `ast_isa_*` decodificam a instrução direto do `instruction`, sem usar o decodificador do RTL, e calculam o resultado esperado.
- **Registrador simbólico** (`ast_isa_regfile_*`): o formal escolhe qualquer registrador de x1 a x31, e o checker mantém uma cópia de 32 bits dele. Uma prova vale para os 31 registradores.

**Restrições (`assume`):**

- `asm_fair_read`, `asm_fair_write`, `asm_fair_halt`: a memória sempre responde em algum momento e o core não fica parado para sempre. Só são necessárias para a prova de liveness. As provas de segurança valem para qualquer latência.
- `asm_bug4_fixed` (opcional, desligada por padrão): exclui o cenário do Bug 4. Ativada com `VCF_ASSUME_BUG4_FIXED=1` (seção 4).
- Até 06/11/2026 havia também a `asm_no_irq`, que fixava as interrupções em 0. Ela foi removida, e por isso as provas de `mepc` e `mcause` de 31/10 deixaram de valer (ver [bug_analysis_misaligned_mepc.md](bug_analysis_misaligned_mepc.md)).

### 3.1 Resultado histórico do RTL original (05/12/2026)

Os números a seguir são o baseline do RTL original, antes das correções aplicadas ao fork em 14/12/2026.

| Execução | Proven | Falsified | Covered |
| :--- | :--- | :--- | :--- |
| RTL real (`./scripts/run_formal.sh`) | 23 | 28 | 11 |
| Bug 4 excluído (`VCF_ASSUME_BUG4_FIXED=1`) | 38 | 13 | 11 |

Todas as falhas foram analisadas e são explicadas por 7 bugs do RTL (lista completa, com contra-exemplos e correções, na seção 7 de [bug_analysis_misaligned_mepc.md](bug_analysis_misaligned_mepc.md)):

- **15 falhas são causadas só pelo Bug 4** e passam a ser provadas quando ele é excluído: todo o `mcause` (exceções e interrupções, incluindo a prioridade), toda a semântica RV32I verificada (`ast_isa_*`), `ast_irq_mcause_flag`, `ast_irq_replays_load_store`, `ast_mepc_is_faulting_pc` e `ast_mepc_misaligned_fetch`.
- **As 13 restantes** são causadas pelos Bugs 1 (escrita em `rd`/CSR durante trap, inclusive em interrupções), 2 e 6 (`minstret`), 3 (`mepc` sobrescrito), 5 (CSR somente leitura) e 7 (CSR inexistente).
- Nenhuma falha é atribuída a erro nas propriedades. A única asserção que estava errada, `ast_bus_word_aligned`, foi corrigida durante a triagem ([triagem_casos_pendentes.md](triagem_casos_pendentes.md), Caso 3).

Conclusões:

1. **Com o Bug 4 corrigido, o RVX executa corretamente todas as instruções RV32I verificadas**, para qualquer programa, latência de memória e padrão de interrupções.
2. **As 8 falhas `misalign-*` da regressão são esperadas.** O próprio RVX as lista em `expected_to_fail` (`dut/rvx/hardware/tests/core/vivado/unit_tests.v`). As referências foram geradas em um alvo com IALIGN = 16 (extensão C). O RVX (RV32I, IALIGN = 32) gera o trap *instruction-address-misaligned*, como a especificação exige para um núcleo sem C.
3. **Os bugs se concentram no tratamento de traps:** efeitos colaterais não cancelados (Bugs 1, 2, 6), a entrada no trap com interrupção pendente (Bugs 3 e 4) e a validação de acesso a CSRs (Bugs 5 e 7).

**Baseline do fork (14/12/2026):** o relatório core contém 51/51 assertions provadas e 11/11 covers alcançados. A soma dos relatórios por módulo é 120 assertions provadas e 41 covers alcançados; o dashboard HVP registra 122 proven e 41 covered porque conta duas propriedades usadas em mais de um requisito (`ast_irq_mcause_code` e `ast_ram_data_integrity`) em cada associação. Na execução desta revisão, os relatórios por módulo somam 122 assertions únicas e 45 covers. O HVP registra 124 proven e 45 covered pelo mesmo motivo; falsified, uncoverable, vacuous e inconclusive são zero. O resumo dos dois resultados está em [pr7-validation-baseline.md](reports/pr7-validation-baseline.md). O dashboard HVP deve ser regenerado após cada regressão formal.

---

### 3.2 `rvx_bus` (05/12/2026)

O checker `rvx_bus_sva.sv` verifica o barramento sozinho, com 5 devices (como no `rvx.v`). O mapa de endereços (`device_start_address`, `device_region_size`) fica **livre**, restrito só às regras de que o decodificador precisa: tamanho potência de 2, início alinhado ao tamanho e regiões sem sobreposição (`asm_size_pow2`, `asm_start_aligned`, `asm_no_overlap`, `asm_map_stable`). Assim, a prova vale para qualquer mapa válido. Se o mapa do `rvx.v` é válido é um requisito do top (`top/memory_map`).

O modelo de referência decodifica por **faixa** (`endereço − início < tamanho`), enquanto o RTL usa **máscara** (`endereço & ~(tamanho − 1) == início`). As duas formas só concordam quando as regras do mapa valem.

| Propriedade | O que verifica | Status |
| :--- | :--- | :--- |
| `ast_bus_select_read`, `ast_bus_select_write` | o pedido chega só ao device dono do endereço, e só enquanto o manager pede | **proven** |
| `ast_bus_select_onehot` | no máximo um device selecionado por vez | **proven** |
| `ast_bus_passthrough` | endereço, dado e strobe chegam aos devices sem alteração | **proven** |
| `ast_bus_unmapped_read`, `ast_bus_unmapped_write` | acesso não mapeado: resposta no ciclo seguinte, com dado 0 e sem erro | **proven** |
| `ast_bus_route_response` | resposta e dado vêm do device selecionado no ciclo anterior | **proven** |
| 7 covers `cov_bus_*` | primeiro e último device, escrita, acesso não mapeado, troca de device, espera | **covered** |

**Teste do próprio checker:** para confirmar que ele não passa por ser fraco, quatro bugs foram injetados numa cópia do RTL (máscara errada, resposta 0 em acesso não mapeado, device selecionado não guardado em escritas, bit do strobe perdido). Todos os quatro foram detectados.

O comportamento em acesso não mapeado (responder 0 sem gerar *access fault*) é uma **decisão de projeto** do RVX, não uma exigência da spec RISC-V. A asserção documenta esse comportamento: se o RVX passar a gerar *access fault*, ela precisa mudar.

### 3.3 Periféricos e top (atualizado em 14/12/2026)

Mesma abordagem do `rvx_bus`: cada checker tem um **modelo de referência** dos registradores, atualizado só pelas escritas do barramento, e compara esse modelo com os registradores do RTL, com os pinos e com as leituras do barramento. Tudo é feito com o app FPV (SVA). Os apps CC e FRV, previstos no plano, não foram usados, porque a licença do CADMICRO só tem as features legadas do VC Formal.

| Módulo | Asserções | Covers | Resultado | Parâmetros e restrições do formal |
| :--- | :--- | :--- | :--- | :--- |
| `rvx_ram` | 6 | 4 | **todas provadas** | `MEMORY_SIZE = 64` (com 8 KB, a prova de integridade não termina em 15 min); endereço simbólico com cópia byte a byte |
| `rvx_mtimer` | 13 | 5 | **todas provadas** | – |
| `rvx_gpio` | 7 | 4 | **todas provadas** | `GPIO_WIDTH = 8` (o `rvx.v` usa 1) |
| `rvx_uart` | 12 | 4 | **todas provadas** | 4 ciclos por bit (`CLOCK_FREQUENCY = 8`, `UART_BAUD_RATE = 2`); recepção com loopback (`uart_rx = uart_tx`) |
| `rvx_spi` | 10 | 6 | **todas provadas** | 2 chip selects; recepção com loopback (`poci = pico`); configuração não escrita durante uma transferência (nem com uma pendente) |
| `rvx` (top) | 14 | 0 | **todas provadas** | `MEMORY_SIZE = 64`; só o checker do top, sem os dos submódulos |

Os parâmetros reduzidos não mudam a lógica verificada (ela não depende do tamanho da memória, do divisor de baud nem da largura do GPIO), só deixam a prova viável.

**Resultado consolidado do fork (`FORMAL_DUT=all RVX_VARIANT=fork`):** 120 assertions provadas e 41 covers alcançados; nenhum falsified, vacuous, uncoverable ou inconclusive. As falhas anteriores dos Bugs 8–10 foram resolvidas no fork: `mtime` parado não altera a metade não escrita, a recepção SPI amostra no clock do sistema apenas em bordas válidas, e `time/timeh` recebem o `mtime` do timer. A asserção de interrupção que era vacuosa também foi corrigida para exigir que a instrução seja suprimida e reexecutada.

**O que foi provado:**

- **`rvx_ram`:** a leitura devolve o último valor escrito, para qualquer endereço; só os bytes do strobe mudam; leitura fora da memória devolve 0; resposta em exatamente 1 ciclo.
- **`rvx_gpio`:** OE, OUT, CLR e SET; os pinos refletem os registradores; leituras.
- **`rvx_uart`:** o quadro de TX bit a bit (start, 8 bits LSB primeiro, stop), escrita ignorada com o transmissor ocupado, READY, recepção de um quadro válido, interrupção mantida até ser reconhecida ou até a leitura de RDATA.
- **`rvx_spi`:** registradores, chip selects, e **os 8 bits de cada transferência, MSB primeiro, nos 4 modos SPI**, com exatamente 8 bordas de amostragem.
- **Top:** todas as ligações de interrupção e de barramento (core ↔ bus ↔ 5 devices), clock e reset, e o mapa de endereços (segue as regras do decodificador e bate com o `docs/hardware.md`).

**Bugs encontrados** (numeração continuando a do relatório semanal, a confirmar):

| # | Módulo | Bug | Contra-exemplo |
| :--- | :--- | :--- | :--- |
| 8 | `rvx_mtimer` | Com o timer parado (`CR.EN = 0`), escrever numa metade do `mtime` altera a outra: escrever `MTIMEH` incrementa a metade baixa, e escrever `MTIMEL` propaga um carry para a alta. O RTL usa `mtime + 1` nas escritas mesmo com o timer parado. Consequências: `mtime` errado, leitura errada e interrupção indevida | `mtime = 0`, `EN = 0`, escrita de 0 em `MTIMEH` → `mtime = 1` |
| 9 | `rvx_spi` | Escrever `CPOL` ou `CPHA` com o SPI parado corrompe o byte recebido (`RDATA`): o `rx_reg` usa como clock um sinal derivado (`clk_edge`), que muda com `CPOL`/`CPHA` e gera uma borda falsa | byte `0xF1` recebido corretamente; escrita de `CPHA = 1`; `RDATA` passa a `0xE3` |
| 10 | `rvx` (top) | Os CSRs `time`/`timeh` sempre leem 0: o `rvx.v` liga o `real_time_clock` do core em `64'b0`, em vez do `mtime` do `mtimer`, contrariando a Zicntr (`time` é uma cópia somente leitura do `mtime`) | `mtime ≠ 0` e `real_time_clock = 0` |

**Teste dos checkers:** bugs injetados de propósito numa cópia do RTL foram todos detectados (RAM: strobe trocado; GPIO: SET sobrescrevendo OUT; UART: stop bit em 0; bus: 4 bugs).

**Observações de projeto (não falham asserções):**

- **`rvx_ram`:** a escrita não verifica o limite da memória. Pela semântica do Verilog, escrita fora do array é ignorada, e é isso que o formal verifica. Mas o RTL marca os bits altos do endereço como não usados, então na **síntese** uma escrita fora do limite pode cair dentro da memória (*aliasing*). No SoC isso não acontece, porque o bus só envia à RAM endereços dentro da região dela.
- **`rvx_ram`, `rvx_uart`:** ignoram pedidos no primeiro ciclo depois do reset (`reset_internal` = `reset | reset_reg`).
- **`rvx_spi`:** o BUSY não reflete uma transferência pendente no ciclo logo depois da escrita em `WDATA`. Na prática o core não lê o BUSY tão cedo.
- **`rvx_uart`:** com um byte recebido e ainda não lido, o receptor fica parado e perde os bytes seguintes, sem indicar *overrun*. O stop bit não é verificado (sem erro de *framing*). A recepção só foi verificada com quadros válidos (loopback).
- **`rvx_mtimer`:** a leitura de um endereço sem registrador devolve o último valor lido, não 0. Escritas parciais ou desalinhadas são ignoradas sem aviso.

## 4. Como Executar

No CADMICRO, a partir da raiz do repositório:

```bash
./scripts/run_formal.sh        # batch: imprime o status de cada propriedade
./scripts/run_formal.sh gui    # GUI: debug de contra-exemplos
```

O script grava o relatório em `synopsys/formal/property_report.rpt` e converte o status de cada propriedade para `synopsys/plan/rvx_formal.data`, que o Verdi Planner usa para a matriz de rastreabilidade. Ele também avisa se alguma propriedade não está ligada a um requisito, ou se o plano cita uma propriedade que não existe.

### Outros módulos

```bash
FORMAL_DUT=rvx_bus ./scripts/run_formal.sh
```

**Regressão formal (todos os módulos):**

```bash
FORMAL_DUT=all ./scripts/run_formal.sh            # ou: ... run_formal.sh coverage
```

Roda cada módulo que tem um `<módulo>_formal.f` em `synopsys/formal`, um depois do outro (o `rvx_core` primeiro), e mostra no final uma tabela com proven, falsified, covered e uncoverable de cada módulo. Um checker novo entra na regressão assim que o seu filelist é criado. Leva o tempo do `rvx_core` (~15 minutos) mais o dos outros módulos. Os modos `trace` e `gui` não fazem sentido para todos os módulos de uma vez, então só funcionam com um módulo.

`FORMAL_DUT` escolhe o módulo (padrão: `rvx_core`). O relatório vai para `property_report_<módulo>.rpt` (ex.: `property_report_rvx_bus.rpt`), e os modos `trace`, `coverage` e `gui` funcionam do mesmo jeito. O `rvx_formal.data` do plano junta o relatório do `rvx_core` com o de todos os outros módulos já verificados, para a matriz mostrar todos. O `rvx_bus` leva poucos segundos.

### Verificar a cópia local do DUT

O padrão continua verificando o submódulo original em `dut/rvx`. Para usar a
cópia completa versionada no próprio repositório em `dut/rvx-fork` (baseada na
tag v3.2, commit `7af8290a770e6cb17e49dea75268a582bff5261f`), há filelists separados:

```bash
RVX_VARIANT=fork ./scripts/run_formal.sh
FORMAL_DUT=rvx_bus RVX_VARIANT=fork ./scripts/run_formal.sh
FORMAL_DUT=all RVX_VARIANT=fork ./scripts/run_formal.sh
```

Os relatórios e dados do Planner da cópia recebem o sufixo `_fork`; traces e logs
também são separados. Isso evita sobrescrever os resultados do DUT original.

### Execução com o Bug 4 excluído

```bash
VCF_ASSUME_BUG4_FIXED=1 ./scripts/run_formal.sh
```

Ativa a restrição `asm_bug4_fixed`, para ver o que mais falharia se o Bug 4 fosse corrigido. Os resultados vão para arquivos separados (`property_report_bug4fixed.rpt` e `rvx_formal_bug4fixed.data`), para que o relatório oficial e a matriz continuem mostrando o RTL real.

### Contra-exemplos sem GUI

Para conexões lentas (X11), o modo `trace` salva o contra-exemplo em FSDB (`fv_trace_save`), converte para VCD (`fsdb2vcd`) e imprime os sinais ciclo a ciclo (`scripts/cex_table.py`):

```bash
./scripts/run_formal.sh trace ast_no_rd_write_misaligned_fetch ast_no_rd_write_illegal
```

```text
cycle  reset  current_state  program_counter  instruction  ...  take_trap  integer_file_write_enable  instruction_rd_address
4      0      2              00000000         0020046f     ...  1          1                          08
```

Os sinais mostrados podem ser trocados com `CEX_SIGNALS="sinal1 sinal2 ..."`. O FSDB fica em `synopsys/formal/traces/` e pode ser aberto depois no Verdi.

### Cobertura formal (*formal core*)

```bash
./scripts/run_formal.sh coverage
```

Para cada propriedade **provada**, o `compute_formal_core` do VC Formal lista os registradores do DUT que os engines precisaram usar na prova. A união desses conjuntos mostra que parte do estado do core as asserções realmente verificam. Registradores fora da união não são verificados por nenhuma prova. O resumo fica em `synopsys/formal/formal_core_summary.txt`.

Evolução (RTL real, sem restrição do Bug 4):

| Data | Bits de flip-flop do DUT no formal core | Registradores |
| :--- | :--- | :--- |
| 31/10/2026 | 160 / 1562 (10,2%) | 14 / 32 |
| 13/11/2026 | 330 / 1562 (21,1%) | 22 / 32 |
| 25/11/2026 | **1284 / 1562 (82,2%)** | 21 / 32 |

O salto de 25/11 vem das propriedades da ISA e de CSRs: as provas do banco de registradores trouxeram o `integer_file` (992 bits), e as do `mscratch` trouxeram o `csr_mscratch`.

Registradores ainda fora do formal core (25/11): `csr_mcause*`, `csr_mepc`, `csr_minstret`, `csr_mtvec`, `csr_mip_meip/msip/mtip`, `csr_utime` e `prev_instruction_address`. Os três primeiros só têm propriedades que hoje falham (Bugs 2, 3 e 4). `csr_mtvec` e `csr_utime` ainda não têm propriedade própria.

Como interpretar:

- O número cresce à medida que entram asserções sobre novas partes do core.
- Só propriedades **provadas** contam. As falsificadas, como as do `mcause` e do `minstret`, não entram até o RTL ser corrigido.
- O formal core é uma **sobre-aproximação**: um registrador estar nele indica que influencia uma prova, não que todos os seus comportamentos estejam verificados.
- Os registradores do próprio checker (`u_rvx_core_sva.*`) são descontados.

A execução completa leva cerca de 15 minutos: a maior parte é a prova de liveness (`ast_live_progress`, uns 11 minutos) e as provas do banco de registradores (uns 2 minutos cada). O relatório fica em `synopsys/formal/property_report.rpt` e o log em `synopsys/formal/vc_formal.log`. Não rode duas execuções ao mesmo tempo na mesma pasta: as duas usam o `vcst_rtdb` e entram em conflito.

> **Licença:** o servidor `27010@pgmicro01.ufrgs.br` só tem as features *legadas* do VC Formal. Sem opção, a ferramenta tenta `fml_base` → `fml_fv` e falha com `LICENSE_CHECKOUT_ERROR`; `-fml_base` e `-fml_elite` dão `LICENSE_MODE_INVALID`. O modo que funciona é **`-fml_ultra`**, que o script já usa. Para rodar manualmente:
>
> ```bash
> module load vc_formal
> cd synopsys/formal
> vc_static_shell -fml_ultra -f run_vc_formal.tcl
> ```

Na GUI, clique com o botão direito na propriedade *falsified* e escolha **View Trace** para abrir a forma de onda do contra-exemplo no Verdi.

---

## 5. Interpretação dos Resultados

| Status | Significado | Ação |
| :--- | :--- | :--- |
| **proven** | A propriedade vale para todos os estímulos e todos os ciclos. | Nenhuma. |
| **falsified** | Existe uma sequência de estímulos que viola a asserção. | Abrir o contra-exemplo na GUI. |
| **vacuous** | O antecedente nunca ocorre. | Rever a SVA ou as assumptions. |
| **inconclusive** | A ferramenta atingiu o limite de tempo ou de profundidade (*bounded*). | Aumentar o tempo ou simplificar a propriedade. |
| **covered** / **uncoverable** | O cenário do `cover` é / não é alcançável. | `uncoverable` indica restrição demais no ambiente. |

---

## 6. Próximos Passos

- ~~Remover `asm_no_irq` e acrescentar propriedades para interrupções~~ (feito em 06/11/2026).
- ~~Cobrir `mepc`, `mcause` e `mtval` para as demais exceções~~ (feito).
- ~~Propriedades do protocolo de barramento~~ (feito).
- ~~Validar formalmente as correções dos Bugs 1–10 no fork~~ (14/12/2026: 120 assertions provadas, 41 covers alcançados, zero falsified ou vacuous).
- ~~Executar a regressão dinâmica do core do fork~~ (54 testes: 46 aprovados, 8 XFAIL esperados, 0 falhas e 0 XPASS; a regressão é do core e não substitui FPV dos periféricos/top).
- Reportar as correções validadas ao projeto do RVX.
- Requisitos do core ainda sem propriedade: valores de reset (PC, `mstatus.MIE`, `misa`), modo *vectored* e campos WARL do `mtvec`, carry de `mcycleh`/`minstreth`, ausência de X no barramento.
- ~~`rvx_bus`, `rvx_ram`, `rvx_mtimer`, `rvx_gpio`, `rvx_uart`, `rvx_spi` e top~~ (feito em 05/12/2026, com FPV).
- Recepção da UART e do SPI com sinais arbitrários (ruído, quadros malformados), além do loopback.
