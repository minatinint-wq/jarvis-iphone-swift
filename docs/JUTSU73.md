# Revisão 73 - selos pela imagem

“Modo Jutsu” passa a usar o YOLOX-Nano treinado em 14 selos de mãos encaixadas.
Origem e hashes: `Resources/JutsuSeals73.json`; licença MIT preservada.
Não exige que o Vision encontre duas mãos completas antes de classificar.
Nenhuma segunda câmera ou chamada à nuvem foi acrescentada.

O mesmo ARFrame fornece uma imagem 416x416 com aspecto preservado e pad114
no lado direito/inferior. BGR float32 0..255, sem normalização de 255.
Modelo Core ML FP16 (~1,8 MB de pesos), cpuAndNeuralEngine. Um trabalho por
vez, sem fila, 8,3 observações/s no máximo; menor cadência sob calor. Resultados
com mais de 300ms, movimento excessivo da câmera ou geração anterior são
descartados. Só roda no Jutsu exclusivo e cessa ao abrir outro módulo/sair.

Score objectness*classe >=0,72, margem >=0,18, caixa válida e estável, três
observações e >=0,24s confirmam um selo. Classes Unknown e sem rótulo não
viram outro selo por causa da receita esperada. Selos errados reiniciam, sem
autocorreção para o próximo esperado. A sequência mantém três etapas.

Depois de “Poder reconhecido”, uma palma aberta observada pelo Vision por
0,4s lança. Isso não é reconhecimento de selos com uma mão: é apenas o gesto
final de lançamento. Ausência de mão não lança; preparo vence em 5s. O
modo de selos de uma mão ainda não foi validado/implementado.

“Jarvis, reset” e os modos normais permanecem. O catálogo existente mostra
14 selos e 14 combinações atualizadas, com HUD compacto nos mesmos dois
olhos. LiDAR não revela dedos atrás da mão: a rede reconhece aparência.

## Validação e limites

A conversão compara tensores contra ONNX Runtime e PyTorch em entradas
zero/cinza/ruído, com tolerância limitada. As fotos de referência do autor
são verificadas com o Core ML compilado nos testes nativos. Elas podem
fazer parte do treino: são teste de integração, não precisão independente.
Não houve novo treinamento. Latência e generalização no iPhone continuam
pendentes de teste físico; nenhuma porcentagem de precisão é anunciada.

Referências do próprio projeto são guardadas para o guia com atribuição.
O manual usa essas fotos reais e as receitas da 73, sem dizer que gestos V/OK
separados equivalem aos selos entrelaçados. A 72 pronta fica preservada.
