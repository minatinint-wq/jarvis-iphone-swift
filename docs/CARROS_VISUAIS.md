# Identificação de carros pela câmera AR — revisão 56

O usuário corrigiu o escopo: quer reconhecer o carro pela aparência, sem consulta
cadastral pela placa. A tentativa inicial de FipeAPI foi retirada do checkout
antes da integração. Na revisão 56 a consulta remota de ano retorna somente quando o usuário pede “qual ano”; não há consulta pela simples leitura de uma placa nem nova câmera.

Usa o classificador AutoVision v5.13.0 (bmoldo/carvision), EfficientNet-V2-S,
897 classes (896 modelos/gerações e fundo), pacote Core ML FP16 de cerca de
44 MB. Código de integração é do Jarvis; pesos/metadados têm licença PolyForm
Noncommercial: uso pessoal e não comercial gratuito, uso comercial depende
de licença própria. Termos completos em CarVisual-LICENSE.txt no aplicativo.
Não apresentar esse modelo como MIT nem embutir numa distribuição comercial
sem rever a licença. Fontes: https://github.com/bmoldo/carvision e release v5.13.0.

Os pesos são baixados com hashes fixos no build. Nunca se baixa nem consulta
um serviço de identificação durante a captura. O modelo não contém todos os
carros do mercado brasileiro (por exemplo, a taxonomia não tem Onix/HB20).
Baixa confiança, fundo e modelos ambíguos ficam sem nome confirmado. Faixa de
anos identifica a geração do catálogo; não é o ano exato do carro observado.

O detector existente localiza o carro automaticamente tanto no AR padrão
quanto no scanner Carros. Não exige pedido nem troca de modo. A mesma fila de inferência passa um
recorte quadrado com contexto ao classificador, no máximo uma vez a cada 0,9 s.
Exige duas observações aceitas em quadros diferentes. O mapa em recuperação
mantém prioridade e suspende esse trabalho. A câmera AR continua ao vivo.
Marca/modelo e confiança aparecem nas caixas dos dois olhos. A voz Jarvis
recebe somente o nome, respeita mute e espera outra fala terminar. O mesmo
nome tem intervalo de 60 s para evitar repetição após mudança de ID do tracker.
O tracker por IoU não prova a identidade de um veículo em oclusões/cruzamentos.

## Testes com fotos e tremor

Seis fotos públicas licenciadas de Civic, Corolla e T-Cross, com origem, autor,
licença e hash em JarvisPhoneTests/Resources/CarVision/fixtures.json.
Três fotos servem à calibração de probabilidade, três diferentes ao teste.
Cada uma é avaliada limpa, com motion blur de 3/5 pixels, pequeno deslocamento
e rotação, e exposição reduzida. As alterações são geradas apenas em memória.

O benchmark usa as classes Swift e o pacote Core ML da produção, não um cliente
de API simulado. Ajusta temperatura/limiar de confirmação com o grupo de
calibração, depois mede erros no grupo separado. Não retreina os pesos da rede.
Pode existir sobreposição dessas fotos públicas com o treino original do
fornecedor, que é desconhecido. Seis fotos não validam a acurácia geral no Brasil.
CarVisualEvidence/report.json registra resultados observados por caso, erros,
rejeições e tempo de CPU no runner — não latência medida no iPhone.

Aceitação: pelo menos dois dos três exemplos limpos devem ter top-1 correto;
nenhum resultado aceito errado no conjunto de teste perturbado; o XCTest
nativo exige reconhecimentos úteis, não apenas rejeitar tudo. Há teste real
de OCR da captura do HUD para conferir o nome em ambos os olhos.

Nenhuma instalação faz parte desta entrega. Precisão física, consumo,
responsividade da mão e voz no aparelho ficam pendentes até o teste no iPhone.

Revisão 54: cores nos quadros de objetos (região central, sem segmentação),
OCR local de marca/modelo de celular em dois quadros e classificações locais
de enquadramento. As últimas não são caixas de localização: aparecem como
“No enquadramento”. Marca/modelo lido de texto pode ser apenas conteúdo de
tela/embalagem; o HUD explicita que não verifica hardware. Modelo de celular
sem texto suficiente fica não confirmado. Não há envio automático de fotos.

## Ano: pedido explícito

“Jarvis, qual ano?” consulta a placa estável do veículo central (ou selecionado).
Marca/modelo visual e OCR de placa continuam automáticos; não gastam consulta.
O endpoint alpha https://fipe.parallelum.com.br/api/v2/plates/{plate} oferece
cinco consultas por mês sem token. A aplicação limita a cinco tentativas/mês,
respeita 429 e os cabeçalhos de cota e não faz retry. Resultados em cache têm
30 dias; a mesma placa não consome nova consulta nesse período. O cache local
usa chave SHA-256, não guarda a placa literal nem dados pessoais do retorno.
Só saem a placa solicitada e a requisição HTTPS; não são enviados quadros.
Sem placa confirmada ou sem ano retornado, não inventa ano pela aparência.
Nenhuma consulta real é feita nos testes: transporte é injetado.

## HUD e óculos (56)

Até cinco caixas no VR, sem menu novo; marcadores de canto, nomes e cores.
Grupos adicionais de plantas e animais dependem da taxonomia nativa do aparelho
e de alta confiança repetida. Não prometem identificação científica de espécie.
A faixa central foi transferida para as bordas externas, com a mesma dimensão
de cada olho; câmera, mundo e HUD usam SpatialEyeLayout. Cantos externos
mascarados; calibração óptica real do suporte ainda precisa ser conferida.
