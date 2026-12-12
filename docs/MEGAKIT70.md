# Mega Kit 70 — poderes e integrações

Um catálogo no Espaço AR existente, com a mesma câmera, sessão, microfone e voz do Jarvis. Diga **“Jarvis, abrir megakit”**. As duas páginas são **“megakit poderes”** e **“megakit integrações”**; também aceitam seleção por indicador durante dois segundos. Não há outra central paralela.

## Poderes

Diga **“ativar repulsor”**, por exemplo. Abra a mão antes de começar; feche a pinça por pelo menos 0,18 segundo e solte para lançar. Desaparecimento da mão cancela a carga e não dispara. Interfaces existentes, controle do PC e Libras têm prioridade sobre os poderes. **“Mão livre”** desarma; **“limpar mega kit”** remove os efeitos temporários.

| Número | Poder | Uso |
|---|---|---|
| 1 | Repulsor | Pinça e solte para disparar. |
| 2 | Raios | Descarga na direção apontada. |
| 3 | Bola de energia | Duas pinças carregam; solte uma delas. Uma mão também funciona. |
| 4 | Escudo mágico | Palma aberta sustenta o escudo. |
| 5 | Telecinese | Pinça sobre modelo do kit ou alvo; mova e solte. |
| 6 | Chicote de energia | Palma manifesta; pinça e solte lança. |
| 7 | Congelar superfície | Exige superfície AR confirmada. |
| 8 | Onda de choque | Efeito e impulso sobre alvos físicos do kit. |
| 9 | Fogo na mão | Partículas acompanham a palma. |
| 10 | Fenda dimensional | Abertura visual sobre superfície confirmada. |
| 11 | Enxame de drones | Doze unidades orbitam a mão. |
| 12 | Arco de energia | Duas pinças ou carga com uma mão. |
| 13 | Construção instantânea | Estrutura local; exige espaço reconhecido. |
| 14 | Transformar superfície | Placas e circuitos sobre área confirmada. |

São efeitos virtuais locais, com sons individuais originais e discretos. A fenda deste kit usa fotografia licenciada: não reconstrói outro cômodo. Até 24 efeitos transitórios e três modelos móveis; os efeitos não entram no mapa privado persistente. Os poderes também podem atingir alvos do jogo da floresta existente.

## Integrações (numeração própria de 1 a 21)

Também é possível dizer **“integração 6 água”**, **“abrir museu”** ou **“abrir radar de chuva”**. O catálogo completo usa itens 15–35 para estas mesmas entradas.

| Nº | Recurso e fonte | Funcionamento e dependências |
|---|---|---|
| 1 | Música — ShazamKit | Usa áudio compartilhado. Catálogo Apple exige capacidade ShazamKit na assinatura e internet. |
| 2 | Sons cadastrados — ShazamKit | “Cadastrar som”: grava dez segundos. “Reconhecer trechos”: compara com catálogo local. Correspondência pode lançar o poder selecionado. Não é reconhecimento universal de qualquer ruído. |
| 3 | Museu — Smithsonian CC0 | Triceratops digitalizado já incluído offline; mamute, Apollo e Discovery sob demanda. Modelos reduzidos para exposição a 40 cm. |
| 4 | Panoramas — Poly Haven CC0 | Quatro fotografias esféricas HDR 1K; primeiro download, depois cache. Sem geometria reconstruída. |
| 5 | Minijogo físico local | Seis alvos, repulsor e telecinese. Exige superfície horizontal livre de 60 cm. Geometria original local, sem pacote Kenney incluído. |
| 6 | Moléculas — PubChem | Átomos e ligações de estruturas 3D, com limite de complexidade; não representam escala real. |
| 7 | Relevo — OpenTopoData | Grade de 81 elevações regionais; não representa prédios nem interior da casa. |
| 8 | Rua — Panoramax | Fotografias históricas próximas, quando há cobertura. Não é transmissão ao vivo. |
| 9 | Natureza — iNaturalist | Espécies registradas historicamente na região e referências fotográficas com licença. Não comprova presença atual. |
| 10 | Avatar — Apple Vision | Pose 2D local convertida para manequim estilizado. Não é escaneamento corporal 3D; cadência limitada para preservar mãos e VR. |
| 11 | Localizador — Nearby Interaction | Outro iPhone UWB participante com Jarvis aberto nos dois. Permissões e hardware compatíveis. |
| 12 | Cabeça — Core Motion | Gestos somente com fone que disponibilize movimento. Ativação explícita. |
| 13 | Livros — Open Library | Título/ISBN, capa, autores, publicação e estante local opcional. “Buscar livro” usa o leitor já existente. |
| 14 | Carregadores — Open Charge Map | Chave pessoal gratuita. Pontos, conectores e dados publicados; não garante vaga disponível. Rota selecionada é a pé no HUD existente. |
| 15 | Mar — Open-Meteo Marine | Previsão regional de ondas e temperatura; não é medição exata da praia. |
| 16 | Chuva — RainViewer | Histórico recente observado em tile de radar; não é previsão futura. |
| 17 | Rádio — Radio Browser | Escolha uma estação HTTPS e reproduza; usa dados. “Parar rádio” encerra. |
| 18 | Luz — WLED local | Controlador na LAN; ações pedem confirmação explícita e verificam estado retornado. |
| 19 | Casa — Home Assistant local | URL e token pessoais; luzes, interruptores e ventiladores em painel projetado. Sem associação automática a aparelhos vistos. |
| 20 | Séries — TVmaze | Metadados, temporadas e episódios, sem streaming de vídeo. |
| 21 | Sol — NASA DONKI/CCMC | Eventos solares públicos. Chave NASA opcional para rota de compatibilidade. |

## Configuração, dados e desempenho

**“Configurar megakit”** abre os campos de credenciais no app. Chaves e tokens ficam no Keychain. WLED e Home Assistant aceitam somente endereço local; suas ações físicas exigem **“confirmar ação do kit”** em até 15 segundos, ou seleção explícita de confirmação. **“Cancelar ação do kit”** descarta.

Rede sob demanda, cache limitado a 64 MB/120 arquivos, respostas JSON limitadas e modelos de até 16 MB/220 mil triângulos. Não abre segundo microfone nem câmera; não consulta todas as APIs em cada frame. Ao sair, interrompe rádio, reconhecimento opcional, gestos de cabeça e descoberta UWB. Não altera voz, lente, sincronização da lâmpada com PC ou geometria privada do quarto.

Compilação e testes automáticos não substituem teste de latência, alinhamento, gesto, volume e conforto no iPhone/VR Box. Capacidade Shazam, UWB, fones e aparelhos físicos exigem validação real separada.
