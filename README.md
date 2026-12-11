# JARVIS XLV para iPhone

O **Vida Real** reúne reconhecimento visual e sonoro, gestos e navegação no mesmo espaço AR. No VR Box, os indicadores aparecem nos dois olhos. Para iniciar, abra o Espaço AR, permita câmera e microfone e ative a escuta do Jarvis.

## O que experimentar na revisão 61

| Durante o uso | O que o Jarvis faz | Conexão |
| --- | --- | --- |
| Ouvir o ambiente | Mostra sons reconhecidos e, quando há evidência suficiente no canto, um nome provável de ave. “Jarvis, que som foi esse?” lê o resultado recente. | SoundAnalysis e BirdNET+ no aparelho. |
| Apontar para folhas, ramos, flores ou frutos | Combina dois classificadores com os nomes da Flora e Funga do Brasil. Pode responder com gênero ou pedir outra vista. | Modelos e catálogo no aparelho. |
| Mostrar o código da embalagem | Lê o GTIN. “Qual é o produto?” procura o nome. “Compare os preços” consulta a mesma embalagem nos catálogos brasileiros e mostra loja, valor e data. | Leitura e cache locais. Primeira consulta por voz pode usar rede. |
| Perguntar “que aves tem por aqui?” ou “pontos de interesse” | Consulta registros regionais do GBIF ou verbetes próximos na Wikipédia em português. | Consulta pontual por localização aproximada, com cache. |

Para comparar na loja, aproxime a embalagem até aparecer o código. As ofertas online dependem da região e do estoque. Registros históricos do Open Prices trazem a data da observação. O valor que vale na compra é o apresentado pelo mercado no caixa ou no fechamento do pedido.

## Compilar e testar

Em um Mac com Xcode e Python 3, execute na raiz:

```sh
python3 scripts/prepare-car-visual.py
python3 scripts/benchmark-car-visual.py
python3 scripts/prepare-ambient61.py
```

Abra `JarvisPhone.xcodeproj`, selecione o esquema `JarvisPhone` e execute os testes. Os workflows **iPhone build and tests** e **JARVIS iPhone via xtool** repetem a preparação dos modelos, testam no simulador e produzem o pacote arm64. Os pesos de áudio são obtidos na compilação. O iPhone já recebe o modelo no pacote. As licenças estão em `JarvisPhone/Resources`; confira as condições de uso antes de redistribuir os modelos.

Configuração do Jarvis, pareamento com o PC e permissões estão no [guia do iPhone](LEIA_PRIMEIRO.md). Os módulos anteriores e seus comandos estão no [guia do Vida Real](docs/VIDA_REAL.md). O [projeto principal da central Windows](https://github.com/minatinint-wq/MARK-XL) reúne os componentes do Jarvis. A edição pública usa os recursos redistribuíveis. O empacotamento personalizado acrescenta localmente o scan particular do usuário.
