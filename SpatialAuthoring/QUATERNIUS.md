# Biblioteca Quaternius — revisão 45

43 modelos novos, de 10 pacotes CC0: 20 personagens com animação de esqueleto
e 23 objetos. O catálogo público contém 74 modelos no total. Não são os 84
pacotes completos do autor, e nenhum pacote pago foi comprado ou redistribuído.

Os arquivos vêm de GLBs do espelho `trebeljahr/quaternius-showcase`, fixados no
commit `0128ca510d653bb04d6d1e4885bd8890b5050b4f`. Cada registro mantém URL,
SHA-256 do original, autor, licença e página oficial do pacote. As dez páginas
oficiais foram verificadas como CC0. As geometrias, pesos e matrizes convertidas
têm hashes próprios. O exportador compara a deformação com a avaliação do Blender
em três poses de cada clipe; erro máximo permitido de 5 mm.

## No iPhone

Feche a mão para abrir o catálogo projetado. Escolha uma coleção: Mechas,
Cyberpunk, Dinossauros, Animais, Fantasia, Criaturas, Medieval, Natureza,
Interiores ou Aventura. Indicador parado por dois segundos seleciona; pinça
continua reservada para arrastar. Os modelos mantêm os mesmos testes de apoio
e área livre do mapa existente. O raio é medido na geometria, incluindo caudas.

Exemplos por voz, dentro do Cenário 3D:

- “Coloca um mecha George.”
- “Adicione um tiranossauro.”
- “Coloca um husky.”
- “Personagem dance.” / “Personagem acene.” / “Personagem ande.”
- “Abrir oficina neon.”
- “Abrir acampamento medieval.”
- “Abrir santuário jurássico.”
- “Abrir jardim de neve.”

As quatro composições são conjuntos compactos para posicionar em áreas livres,
não reconstruções novas da casa inteira. O quarto cyberpunk e seu registro
privado continuam separados dessas composições e preservam o mobiliário.

George fica no aplicativo para um primeiro teste offline. Os outros modelos
baixam quando escolhidos, com verificação de tamanho e SHA-256. Depois do
download, os arquivos e o catálogo permanecem locais para reabrir offline.
O primeiro download exige conexão. Nenhum download ocorre a cada quadro.
Cada personagem exibe somente as ações existentes no seu arquivo.

## Biblioteca pública

https://jarvis-spatial-library.minatinint.workers.dev

O navegador oferece categorias, prévia 3D e seleção da animação original.
Modelos, texturas e fontes CC0 podem ser públicos. Scans, fotos, coordenadas,
posições de portas/móveis e arquivos privados da casa nunca entram no publicador.

## Reprodução

`scripts/build-quaternius-library.py` recebe um índice de fontes e uma pasta de
saída. Execute com Blender 4.5; não exige instalar ou abrir a interface do Blender.
O índice contém pack, name, path, url, sha256, animations e skins do GLB original.
O manifesto leve `SPATIAL_QUATERNIUS.json` registra o resultado no app.
`scripts/build-spatial-cloud-library.py --additional caminho/catalog-models.json`
publica somente os arquivos nomeados pelos manifestos de assets licenciados.

As medidas do quarto e o posicionamento em escala real continuam sujeitos à
validação no iPhone; imagens de teste não comprovam alinhamento físico.

## Cozinha orbital

No quarto cyberpunk, atravessar a porta muda para um segundo ambiente na cozinha.
Voltar pela mesma abertura recupera o quarto. A troca usa o cruzamento contínuo
da porta registrada, com rastreamento válido; não usa GPS nem distância arbitrária.
A geometria da cozinha vem do lado externo do scan privado, recortada no referencial
do quarto. Piso, teto e paredes recebem painéis metálicos e iluminação ciano.
Os móveis reais não são pintados: uma malha sem cor mantém a oclusão à frente
do cenário. O estado da cozinha é salvo no mesmo mapa. Mapas antigos continuam
legíveis, pois o campo adicional é opcional. O teste físico da passagem e da
qualidade do scan da cozinha ainda precisa ser feito no aparelho.

## Mão e corpo à frente

A captura normal mantém segmentação de pessoa e profundidade bruta quando a
combinação é suportada pelo aparelho. A malha estática do cômodo continua
desligada fora do escaneamento explícito. Um campo de profundidade próximo,
limitado a 1,2 m, gera uma malha sem cor que cobre conteúdo virtual mais distante.
Ele usa as intrínsecas e a pose do mesmo ARFrame da imagem, em AR e em óculos.
Valores inválidos, baixa confiança e saltos de profundidade não geram triângulos
entre dedos e fundo. Resultados atrasados são descartados. A análise é limitada
a 20 Hz, ou 10 Hz com aquecimento; não é salva nem transmitida para o servidor.
O recorte de pessoa do modo óculos usa a resolução completa da câmera.
Essa validação automática usa profundidade sintética e renderização real;
dedos, iluminação e movimento reais precisam do teste no iPhone.

## Entrada neutra (revisão 46)

Abrir Cenário 3D recupera o referencial do mapa e lê superfícies por oito segundos,
sem reativar floresta, cozinha, portal, objetos ou janelas da visita anterior.
Preferências antigas de floresta são ignoradas. A projeção de entrada não altera
os bytes do arquivo salvo; o mapa medido e a âncora de registro são mantidos.
O anúncio de pronto exige superfícies classificadas e localização estável, e ocorre
uma vez. Depois o usuário escolhe ambiente, portal ou modelo por voz/catálogo.
O alinhamento solicitado refina os melhores encaixes com correspondências da
geometria, preservando gravidade e escala; rejeita erro médio de 6 cm ou mais.
Isso não equivale a uma certificação de precisão física nem melhora as texturas
do bosque. A aparência e o alinhamento em casa ainda exigem teste no aparelho.
