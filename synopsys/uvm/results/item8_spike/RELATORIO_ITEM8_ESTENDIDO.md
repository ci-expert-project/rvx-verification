# Item 8 Estendido — Comparação Spike e Verificação UVM

Data: 2026-12-22

## 1. Objetivo

Comparar a execução dos testes RV32I do RVX com o simulador Spike,
utilizando ELF convertidos a partir dos programas HEX, e complementar
a análise com evidências do ambiente UVM.

## 2. Execução Spike

Fonte dos programas:
- dut/rvx/hardware/tests/core/unit_tests/programs/

Referências históricas:
- dut/rvx/hardware/tests/core/unit_tests/references/

Resultados:
- Programas processados: 54
- ELF executados: 54
- EXECUTION_PASS: 54
- Assinaturas coincidentes: 46
- Assinaturas divergentes: 8

EXECUTION_PASS indica que o marcador de término e os ponteiros da
assinatura foram identificados. Não representa, isoladamente,
aprovação da comparação de assinatura.

## 3. Divergências de assinatura

Os oito casos divergentes são:

1. misalign-beq-01
2. misalign-bge-01
3. misalign-bgeu-01
4. misalign-blt-01
5. misalign-bltu-01
6. misalign-bne-01
7. misalign-jal-01
8. misalign2-jalr-01

Em todos os casos:
- Palavras esperadas: 68
- Palavras obtidas: 68
- Palavras coincidentes: 63
- Palavras divergentes: 5
- Primeira divergência: endereço 0x00001080

Os seis casos de branch apresentam divergência na primeira palavra
da assinatura, com valor obtido zero e valores históricos esperados
de 1 ou 3.

Para misalign-jal-01:
- Spike: 0x56FF75D1
- Referência histórica: 0x0000002B

Para misalign2-jalr-01:
- Spike: 0x00000002
- Referência histórica: 0x00000017

## 4. Interpretação arquitetural

Os programas exercitam transferências de controle cujo destino
não satisfaz o alinhamento de instruções RV32I com IALIGN=32.

A arquitetura prevê exceção de instruction-address-misaligned
quando uma transferência de controle tomada produz um destino
desalinhado.

Assim, as diferenças observadas são consistentes com a execução
do caminho de exceção, em vez do caminho legado presumido pelas
assinaturas históricas.

Essa interpretação deve ser preservada como classificação técnica
das divergências. Não se deve substituir as referências históricas
sem uma validação independente da intenção original dos testes.

## 5. Evidências UVM — JAL e JALR

Foram executados:
- misalign-jal-01, seeds 1 e 2
- misalign2-jalr-01, seeds 1 e 2

Nos quatro logs:
- SIM_EXIT=0
- REF_TRAP: 1
- traps=1
- mret=1
- fetches_descartados=2
- Reference Model errors=0
- Escritas esperadas=18
- Escritas validadas=18
- Scoreboard errors=0
- UVM_FATAL=0

As assinaturas históricas continuam divergentes e geram:
- HEX_SIG_MISMATCH
- HEX_SIG_FAIL
- HEX_NO_SIGNATURE_PASS

Esses erros pertencem à comparação com a assinatura histórica.
Não devem ser confundidos com erros de transação do scoreboard.

## 6. Limitações e ressalvas

1. A classificação dos oito casos é baseada nas assinaturas,
   nas evidências de execução Spike e na semântica de alinhamento.
2. EXECUTION_PASS não significa SIGNATURE_PASS.
3. Os quatro logs UVM detalhados apresentados neste relatório
   correspondem a JAL e JALR, com duas seeds cada.
4. Não se declara aprovação UVM dos seis testes de branch com
   base apenas nos resultados Spike.
5. A conversão HEX para ELF utiliza uma heurística de segmentos
   de memória. A equivalência completa dos atributos ELF e do
   mapa de memória ainda deve ser considerada uma limitação.
6. Nenhuma alteração de RTL ou das referências históricas foi
   realizada nesta etapa.

## 7. Conclusão

A comparação Spike foi concluída para os 54 programas:
46 assinaturas coincidentes e 8 divergentes.

Os casos divergentes pertencem à família de testes de transferência
de controle com destino desalinhado.

Os testes UVM JAL/JALR apresentam evidência consistente de trap,
retorno por mret e validação de todas as 18 escritas pelo scoreboard,
em duas seeds.

O resultado deve ser registrado como:
- Execução Spike: concluída.
- Comparação de assinaturas: 46 PASS / 8 divergentes.
- UVM JAL/JALR: transações validadas; assinatura histórica divergente.
- UVM branch: classificação Spike disponível; aprovação UVM detalhada
  não reivindicada neste relatório.

Não foram mascarados erros nem alteradas as referências para
produzir aprovação artificial.
