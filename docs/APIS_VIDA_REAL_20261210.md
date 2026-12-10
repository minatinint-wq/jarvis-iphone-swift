# Pesquisa — Vida Real, 10/12/2026

Pesquisa de documentação oficial; não é benchmark de precisão/latência. Nenhuma
conta criada, crédito comprado, imagem da casa enviada ou nova API integrada.
A versão instalada é a 58; esta pesquisa acompanha o desenvolvimento da 59.

| Opção | Uso proposto | Gratuidade/custo verificado | Observação |
|---|---|---|---|
| [Pl@ntNet](https://my.plantnet.org/pricing) | Flores, folhas e espécies de plantas | 500 identificações/dia grátis | Chave e atribuição; comparar fotos brasileiras, nomes científicos e alternativas |
| [Moondream](https://moondream.ai/pricing) | Perguntas visuais, caixas, pontos e máscaras por descrição | US$5/mês em créditos; depois tokens. 3.1: US$0,30/M entrada e US$1/M saída | API pronta; não depende de uma lista curta de objetos. Conversão de moedas, impostos e latência não medidos |
| [CarNET](https://carnet.ai/) | Marca/modelo/geração/cor pela aparência | Trial de 300 chamadas por 3 meses, aprovação, sem cartão; depois pago | Não exige placa. Catálogo público: 1.673 modelos/3.910 gerações; BYD listado, mas a página BYD consultada não contém Dolphin. Não prometer todos os chineses |
| [TrafficEye MMR](https://trafficeye.ai/vehicle-make-model-recognition-api) | Carros pela aparência, inclusive sem placa | Créditos de teste anunciados sem quantidade confirmada; pacotes pagos | [Preço](https://trafficeye.ai/buy/pricing): 10.000 Eyecoins/€10; ANPR custa 1 e MMR opcional +1. Confirmar cobrança para MMR isolado antes de contratar |
| [Plate Recognizer MMC](https://api.platerecognizer.com/v1/api-reference/) | Veículos/placa com make/model/color | MMC é adicional pago | Não confundir cota gratuita de leitura de placa com reconhecimento visual de modelo |
| [Kindwise](https://www.kindwise.com/faq) | Plantas, insetos, cogumelos | 100 créditos de teste; depois €0,05 a €0,01/crédito conforme volume | Produtos especializados têm chaves separadas; trial não é cota gratuita permanente |
| [Google Cloud Vision](https://cloud.google.com/vision/pricing) | Rótulos, localização de objetos, logos, OCR e cores | Primeiras 1.000 unidades/mês por recurso grátis; depois label US$1,50/1.000 e localização US$2,25/1.000 na faixa inicial | Cada recurso aplicado é cobrado separadamente. Rótulos genéricos não provam espécie/modelo exato |
| [Gemini](https://aistudio.google.com/docs/pricing) | Interpretação geral da cena e respostas estruturadas | Modelos selecionados com faixa grátis limitada; pago por tokens | Imagem, detecção e segmentação documentadas. No gratuito, conteúdo pode ser usado para melhoria de produtos; quotas dependem do projeto/modelo |
| [Imagga](https://imagga.com/pricing) | Etiquetas, categorias e paletas | Página atual: 100 chamadas grátis; Indie US$79/mês | Termos antigos mostram outra cota; usar tabela atual. Para cor simples, priorizar cálculo local |
| [SerpApi Lens](https://serpapi.com/google-lens-api) | Buscar produtos/eletrônicos semelhantes e referências visuais | [250 buscas/mês grátis](https://serpapi.com/pricing) | Serviço terceiro que extrai resultados do Lens; não é uma API oficial de reconhecimento do Google. Correspondência visual não verifica hardware |
| [Open Food Facts](https://openfoodfacts.github.io/openfoodfacts-server/api/) | Produto identificado por código de barras | Base/API aberta; limite atual de leitura 15/min/IP | Enriquecimento de produto, não classificador de qualquer embalagem. Não enviar fotos automaticamente para contribuições públicas |
| [BioCLIP 2](https://huggingface.co/imageomics/bioclip-2) | Animais, plantas e fungos pela aparência | Modelo MIT; hospedagem/compute à parte | Modelo ViT-L/14, não API gratuita pronta; não pressupor desempenho no iPhone 13 ou PC fraco |
| [Grounding DINO](https://github.com/IDEA-Research/GroundingDINO) | Detector por vocabulário aberto | Apache 2.0; hospedagem à parte | Caixas por texto; não substitui identificação fina de espécies ou modelo de automóvel |
| [RF-DETR](https://github.com/roboflow/rf-detr) | Detector/segmentação mais recente para testar contra YOLO Tiny | Código e pesos N/S/M/L e Seg Apache 2.0; variantes têm outras licenças | Modelos COCO padrão continuam com 80 classes; trocar detector não cria catálogo ilimitado |
| [SoundAnalysis Apple](https://developer.apple.com/videos/play/wwdc2021/10036/) | Mais de 300 sons comuns locais | Framework do aparelho, sem tarifa por chamada | Categorias de som, não espécie de pássaro. Compartilhar entrada de áudio com a escuta, não abrir outro microfone concorrente |
| [BirdNET](https://birdnet.cornell.edu/analyzer/) | Identificação especializada por som | Modelos locais; licença depende da versão | V2.4: CC BY-NC-SA. Demo atual V3 roda local no navegador e anuncia 11.709 espécies; rever licença do artefato escolhido |
| [Apple Vision](https://developer.apple.com/documentation/vision/vngenerateforegroundinstancemaskrequest) | Máscaras de primeiro plano, OCR, códigos, rastreamento | No aparelho | Candidato para cor por máscara em vez de retângulo; não é segmentação semântica universal |

## Prioridades

1. Manter detecção/rastreamento, cor, texto e UI locais. Mesma sessão ARKit 1×.
2. Especialista para plantas: Pl@ntNet. Carros: testar CarNET/TrafficEye com Onix,
   HB20, BYD Dolphin/Yuan, GWM, Chery e Leapmotor antes de escolher.
3. Moondream como candidato geral para perguntas e alvos por linguagem natural.
4. Busca Lens somente sob pedido para produtos/modelos desconhecidos.
5. SoundAnalysis local para sons comuns; BirdNET separado para espécies por canto.

## Integração proposta

Um espaço Vida Real; ferramentas são ações/focos, não câmeras/telas separadas.
Reconhecimento básico permanece disponível ao desenhar, tocar cordas ou sinalizar,
com menor frequência durante ferramentas de mão e suspensão durante leitura LiDAR.
Chamadas remotas são por objeto estável, com cache e limite de concorrência,
nunca por quadro de vídeo. Resultado atrasado deve ser descartado se seu alvo
saiu da cena. Contagem de orçamento por provedor, sem gasto automático acima da cota.
Score do modelo não é probabilidade calibrada de estar certo.

Som proposto: HUD silencioso por padrão, consulta por voz “que som é esse?” e
anúncios opcionais escolhidos pelo usuário. Essa função ainda não está integrada.
Som desconhecido não recebe identidade inventada; nenhuma gravação fica salva por padrão.

## Medir antes de escolher

Fotos públicas/consentidas com exemplos do Brasil, variações de tremor, distância,
luz e obstrução; separar calibração do teste. Medir precisão por categoria,
rejeições/erros aceitos, p50/p95 até HUD, FPS do AR, mão, calor e consumo.
Dados de catálogo e números de marketing não substituem esse ensaio.

## Próximas experiências para o HUD do Vida Real

Pesquisa de 10 de dezembro de 2026. As posições dos testes abaixo são de pontos públicos. A revisão 60 já usa a adsb.lol para aviões. As seis opções abaixo são propostas para uma atualização futura.

| Fonte | Experiência com os óculos | Acesso e limite prático |
|---|---|---|
| GBIF | Quando a câmera tiver duas hipóteses para uma árvore, acrescentar “há registros desta espécie na região”. Armazenar a lista regional em cache. Árvores ornamentais e espécies raras podem estar ausentes. | Leitura pública, geralmente sem chave, com limites dinâmicos. Teste real por nome científico e país retornou 331 ocorrências georreferenciadas de *Jacaranda mimosifolia* no Brasil. Os registros são históricos. [GBIF](https://techdocs.gbif.org/en/openapi/v1/occurrence) |
| CelesTrak | Exibir a trajetória prevista da Estação Espacial Internacional, sua direção e o horário da próxima passagem. Para anunciar visibilidade a olho nu, calcular iluminação da estação, horizonte e luminosidade do céu. | A consulta pública retornou a ISS, catálogo 25544, com época orbital de 10/12/2026. Baixar os elementos uma vez por atualização e calcular a posição com SGP4 no iPhone. [Formatos e política de consulta](https://celestrak.org/NORAD/documentation/gp-data-formats.php) |
| Wikipédia em português · GeoSearch | Ao olhar para um prédio conhecido, exibir um cartão com nome e distância. Quando houver vários candidatos na mesma direção, usar o texto lido na fachada para desambiguar ou mostrar apenas “por perto”. | Consulta pública por coordenadas. No teste perto do MASP, retornou o Museu de Arte de São Paulo, o Belvedere Trianon e a Avenida Paulista. A coordenada do artigo indica o local aproximado. [GeoSearch](https://www.mediawiki.org/wiki/API:Geosearch) |
| eBird | Combinar uma hipótese local pelo canto com aves observadas recentemente na região. O cartão pode exibir “canto compatível” e a data do registro regional. | A API de observações requer chave pessoal. Os registros ajudam a ordenar hipóteses. O reconhecimento do som precisa de um classificador separado. Pesquisa documental. [Cornell Lab](https://support.ebird.org/en/support/solutions/articles/48000838205-download-ebird-data) |
| SPTrans · Olho Vivo | Em um ponto da cidade de São Paulo, ler o letreiro e mostrar linha, sentido e previsão de chegada. Se dois ônibus da mesma linha estiverem próximos, mostrar a previsão do ponto até distinguir os veículos. | Requer cadastro e token da SPTrans. Outras cidades precisam de uma fonte municipal. Pesquisa documental. [Documentação da SPTrans](https://www.sptrans.com.br/desenvolvedores/api-do-olho-vivo-guia-de-referencia/documentacao-api) |
| ShazamKit | Ao perguntar “Jarvis, que música está tocando?”, mostrar faixa e artista em um cartão discreto. Usar os mesmos buffers do microfone da escuta do Jarvis e oferecer a abertura no Spotify por voz. | O catálogo da Apple usa assinatura acústica e requer habilitar ShazamKit no App ID. Compatibilidade com o provisionamento atual ainda precisa de teste. Pesquisa documental. [ShazamKit](https://developer.apple.com/shazamkit/) · [Configuração do App ID](https://developer.apple.com/help/account/services/shazamkit) |

Primeiro teste sugerido para o Brasil: comparar as hipóteses botânicas do iPhone com e sem o contexto regional do GBIF em fotos de árvores ornamentais com e sem flor. Medir quantas espécies certas sobem no ranking e quantas identificações erradas recebem confiança excessiva. Para o céu, experimentar a ISS antes de ligar centenas de satélites ao visor.
