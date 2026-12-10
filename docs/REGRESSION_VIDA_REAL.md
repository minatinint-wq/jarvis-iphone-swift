# Regressão entre módulos — Vida Real

## Revisão 56 — HUD clean e óptica sem faixa central

Base de código 55: `4147c69751aab42a46ae334e19abdaa1d6b18cf2` (verificação ainda em curso ao iniciar 56).
SpatialEyeLayout.frames → vídeo físico/Metal → HUD e controles dos dois olhos.
Mantém a largura/altura anteriores, une as janelas no centro e divide a área
preta reservada entre as bordas externas. Máscara arredonda só cantos externos.
Teste GPU agora verifica imagens completas iguais nas posições derivadas do
layout, bordas externas pretas e ausência de intervalo central; não remove
as verificações de orientação nem de composição 3D.
HUD limitado a cinco caixas no headset, marcadores de canto e legendas curtas.
Catálogo de grupos de plantas/animais ampliado por identificadores suportados
pelo Vision, com limiar 0,85 e duas observações. Grupo visual não prova espécie.
105 testes selecionados + xtool no mesmo SHA; alinhamento óptico físico pendente.


## Revisão 55 — consulta de ano somente por voz e detector sem distorção

54 não entregue: 99/100 testes passaram; a foto completa do Civic não produzia
uma caixa no detector com scaleFill. Diagnóstico real em macOS: scaleFit
produziu car com 0,995 contra zero resultados em scaleFill. Corrigido o
pré-processamento, mantendo o teste da câmera completa obrigatório.
FipePlateLookup → RealLifeEngine.requestVehicleYear → placa estável do alvo
central → HUD/identificationReply. Ler placa nunca chama a API; somente ação
consultar ano veiculo. Teste com transporte injetado verifica zero chamadas
antes da voz, cache, persistência, coalescência, limite cinco/mês e 429 sem retry.
Executar os 103 testes e xtool no mesmo SHA; nenhuma placa real é consultada
na validação automática. O endpoint alpha e sua cota são documentados em
https://deividfortuna.github.io/fipe/v2/ (verificado em 2026-12-06).


## Revisão 54 — quadros automáticos do AR

Base verde: `25309b359ec7313816e604944454b3db5a9075f0` (53, 96 testes).
Correção: o classificador de carros e HUD não podem depender de abrir Carros
ou pedir uma identificação. `.vision` padrão → frames reais YOLO/Core ML →
consenso → quadro com nome e fila de narração. Cores de regiões de objetos,
marca/modelo de celular por texto visível repetido e categorias de enquadramento
por Vision nativo são enriquecimentos locais; não verificam cadastro ou hardware.
Dependências: `rg "identifiesObjects|sceneTags|deviceVotes|carAnnouncements" JarvisPhone`.
Propagar para HUD dos dois olhos, voz, mapas, gestos e câmera compartilhada.
Executar os 100 testes selecionados e xtool ui_only no mesmo SHA. Teste real
de frames por pixel buffer protege o caminho automático, além de OCR e capturas.
BYD modernos, Changan e Leapmotor ainda não cobertos pelo classificador local;
não apresentar o catálogo atual como adequado a todos os carros brasileiros.


## Revisão 53 — reconhecimento visual de carros, sem consulta de placas

Base verde: `2d944df662e157d615f839f36525162697da4f99` (52, 89 testes).
Mudança: CarVisualClassifier/CarVisualCatalog → RealLifeFrameProcessor →
RealLifeEngine → HUD dos dois olhos/voz Jarvis. Evidências de dependência:
`rg "carMatch|carAnnouncements|CarVisual|speakCarVisualResult" JarvisPhone`.
Propagar para visão/câmera compartilhada, AR/mapas/gestos e áudio.
TEST-CAR-VISUAL-053 cobre modelo Core ML real, fotos independentes e tremor,
consenso, rejeição, recorte, deduplicação da fala e OCR do nome nos dois olhos.
Aceitação autorizada: bootstrap com hashes, benchmark/calibração em macOS,
ios-build.yml verification_only=true com os 96 identificadores selecionados
e xtool-phone.yml ui_only=true no mesmo SHA (limites 20/25 minutos).
Nenhuma consulta a placa real, serviço pago ou instalação no iPhone.


## Revisão 52 — controle só de mídia não assume as mãos, sem instalação

Base verde: `49742867f90f425b8e2b2e95a0f9c44c2e9fb80a` (51, 88 XCTest).
SpatialRemoteInput.connected agora exige perfil com ponteiro (mouse/gamepad);
teclado sozinho só conta com a opção explícita `keyboardPointer` (padrão off).
Consumidores: WallARController.remote.onChange → SpatialHands.preferredHand e
o bloqueio de gestos do painel; ambos dependem de `remote.active`.
TEST-REMOTE-052 (`testMediaKeyboardAloneDoesNotTakeOverTheHands`) cobre a
regra e a persistência. Executar os 89 identificadores de
`scripts/vida-real-tests.txt` no mesmo SHA (ios-build verification_only,
xtool-phone ui_only). Modelo real do controle do VR Box ainda pendente.

## Revisão 51 — entrada híbrida, sem instalação

Base verde: `321c22e6e5c23540c3bdc126fdf3186001f95bf1` (50, 85 XCTest).
SpatialRemoteInput → WallARController → SpatialPanel/SpatialDesktop; preferência
de lateralidade → SpatialHands → RealLifeEngine/Libras/gestos. Dependências:
`rg "remote\\.|preferredHand|SpatialRemoteControls|remoteScroll" JarvisPhone`.
TEST-REMOTE-051 cobre limites do cursor, zona morta, pausa, clique único ao
soltar, cancelamento na desconexão e preferência de mão persistida. Eventos
antigos têm geração de vínculo; sair do app remove handlers e zera eixos.
Entrada remota só atua com interação AR pronta; rolagem usa o protocolo já
existente da ponte, sem inventar comandos de mouse. A mão escolhida usa a
lateralidade observada pelo Vision; lado desconhecido não vira mão direita.

Propagação: executar os 88 identificadores em `scripts/vida-real-tests.txt`
no `ios-build.yml` (verification_only=true) e `xtool-phone.yml` (ui_only=true),
mesmo SHA, limites 20/25 minutos. Rede/SDK/macOS dentro da compilação solicitada.
Resultados devem ser registrados pelo empacotador; estado atual: execução pendente.
Compatibilidade do controle ainda desconhecido, conforto VR, lateralidade real
e lag da mão exigem aparelho/controle. Não instalar nesta entrega.


Base: revisão 46, commit `798959a552748f4173dd62d23a23d0c3c38386f9`.

Revisão 48: base verificada `aee9f782f913f6a1a23bb9cc30b66dad4ec25119`
(71 XCTest aprovados; usuário confirmou reconhecimento, relatou recuperação do
Cyberpunk parada após a primeira leitura). TEST-AR-RECOVERY-048 cobre repetição
automática; TEST-AR-CONTINUITY-048 cobre estado lembrado e projeção retida;
TEST-HAND-CROP-048 cobre indicador parcialmente enquadrado sem gesto inventado.

Propagação desta correção: WallARController → RoomForestRegistration,
SpatialArchive/ScannedRoomWall → sala/porta/cozinha, RealLifeEngine → voz/HUD,
SpatialHands/HandPoseInput → gestos/cordas/Libras. Evidência: `rg
"roomRecovery|projectionContinuity|rememberScene|setSpatialCapturePriority|partialPointer"
JarvisPhone`. Aceitação: `ios-build.yml` com `scripts/vida-real-tests.txt`
(78 casos selecionados) e `xtool-phone.yml` com `ui_only=true`, no projeto Swift,
limites de 20/25 minutos. O runner usa fixtures públicas e os testes reais do
detector; alinhamento físico e foco da câmera continuam exigindo o iPhone.

| Módulo alterado | Consumidores | Evidência de dependência | Aceitação |
|---|---|---|---|
| PhoneMedia/PhoneWakeListener | RemoteAssistant, áudio, Vida Real | `rg "WakeConversationWindow|wake\." JarvisPhone` | RealLifeVoiceTests + testes de mute e mídia existentes |
| RealLifeMode | RemoteAssistant, PhoneController, host AR | `rg "RealLifeMode|realLifeMode" JarvisPhone` | RealLifeVoiceTests, RealLifeCoreTests |
| SpatialHands | gestos AR, instrumentos, Libras | `rg "onSample|onLandmarks" JarvisPhone` | testes de mão/gestos anteriores + RealLifeLibrasTests |
| RealLifeEngine | HUD, ARSession, sampler, OCR | `rg "realLife\." JarvisPhone` | RealLifeCoreTests + carregamento e inferência Core ML reais |
| InstrumentPlayer | estúdio antigo, strings unificadas | `rg "InstrumentPlayer" JarvisPhone` | testes de banco/sampler e modo compartilhado |
| PhoneAction/Atalhos | Dashboard, deep links, AppIntents | `rg "PhoneAction|PhoneActionParameter" JarvisPhone` | decode de ações antigas/novas e XCTest |

Mudança externa em qualquer linha exige seus testes e os consumidores acima.
O comando de aceitação nativo é o workflow `ios-build.yml`, com identificadores
de teste registrados em `scripts/vida-real-tests.txt` no ambiente
de desenvolvimento. O workflow executa `xcodebuild ... test`, exporta o xcresult
e as capturas. O pacote físico é compilado separadamente com `xtool-phone.yml`.
Não há aprovação automática apenas porque o diff parece correto. Teste físico
de câmera, microfone, timbre, idioma e alinhamento permanece separado.

## Revisão 49 — catálogo de gestos rápidos

Base aprovada e instalada: `0bb39bd27e3f0faddcad9195a2aa03f508d7e6eb` (48).
Mudança: RealLifeSimpleGesture/RealLifeSignReader → RealLifeSignProcessor →
RealLifeEngine → HUD dos dois olhos e catálogo; RealLifeSignProfile →
RemoteAssistant/RealLifeMode → comandos locais. Evidência reproduzível:
`rg "RealLifeSignProfile|RealLifeSimpleGesture|RealLifeSignReader|signHistory" JarvisPhone`.
TEST-SIGN-CATALOG-049 cobre oito configurações, lateralidade, diferença ILY/rock,
três observações em 200 ms, lacunas, dados inválidos e troca de perfil.
TEST-SIGN-VOICE-049 cobre roteamento fechado por voz, sem rede nem segunda câmera.
Aceitação: `ios-build.yml` com os 85 identificadores de `scripts/vida-real-tests.txt`
e `xtool-phone.yml` com `ui_only=true`, mesmo SHA. Máximos 20/25 minutos,
macOS/SDK e rede GitHub já autorizados pela atualização. Execução nativa pendente.
As poses geométricas dos testes são fixtures cinemáticas, não imagens de usuários:
acurácia com câmera, luz e diferentes mãos permanece teste físico separado.
Os pesos/quinze letras de Libras permanecem intactos. Os gestos convencionais
não se apresentam como novas palavras de um tradutor de Libras.

## Revisão 57 — conversa completa no AR, câmera 1×

Base instalada: b4037c598191a1c5159843acc4cef4a79de943ad (56).
TEST-AR-CONVERSATION-057 reproduz o transcript real: chamada, resposta de saudação,
pedido geral sem repetir Jarvis, comando AR, mute e nova chamada. O teste não
abre microfone nem aciona dispositivos. TEST-AR-GENERAL-057 confere que luz,
cafeteira e hora continuam no assistente e não no interpretador de cena.
Propagação: PhoneWakeListener/PhoneMedia → RemoteAssistant → comandos locais e
ponte; WallARController → captura, reconhecimento e mapa. Evidência:
`rg "WakeSpeechGate|conversationEngaged|updateRecognitionPriority" JarvisPhone`.
Aceitação autorizada: ios-build.yml com scripts/vida-real-tests.txt (107 testes)
e xtool-phone.yml ui_only=true no mesmo SHA. Limites 20/25 minutos, macOS e
rede GitHub. Execução pendente; testes físicos de microfone, luz Tuya, mapa e
conforto no visor não são substituídos por transcripts de teste.
A câmera permanece ARKit 1×, sem sessão de captura 0,5× concorrente. A moldura
periférica é estática e não captura toques. Reconhecimento pesado fica suspenso
na calibração inicial e relocalização; timeout não descarta automaticamente o
mapa carregado. Os scans privados não entram no GitHub.

## Revisão 58 — recuperação com limite e fallback da versão 56

Regressão física relatada na 57 (40d58fc): leituras sem fim impediram abrir o
Cyberpunk. A 57 passou nos 107 testes de simulador, mas esses testes não provaram
recuperação do quarto real. Revertido o bloqueio do fallback introduzido nessa
versão: um mapa inicial não reconhecido pode ser suspenso em memória uma vez,
como na 56; o arquivo continua protegido contra autosave durante a sessão livre.
Uma cena já localizada não recebe reset automático. Geometria ainda precisa de
encaixe único; nenhum limiar de precisão foi relaxado.

A comparação geométrica termina após três leituras de 8 s e intervalos de 2 s.
Retomada/cleanup não rearmam um ciclo esgotado; o usuário diz recalibrar para
reiniciar. Câmera, menus e assistente continuam disponíveis após a pausa.
TEST-ROOM-BOUND-058 exercita 1.000 chamadas posteriores sem nova tentativa,
reinício explícito e sucesso na terceira leitura. TEST-MAP-FALLBACK-058 verifica
fallback único e proteção da cena confirmada. O teste já existente
FailedMapRecoveryPreservesTheArchiveAndUnlocksNewObjects verifica os bytes do
arquivo antes/depois da suspensão e bloqueio do autosave.

Dependências: SpatialRoomRecoveryCycle/SpatialProjectionContinuity →
WallARController → ScannedRoomWall/SpatialWorld/RealLifeEngine/voz.
Evidência: rg 'roomRecovery|shouldReleaseUnlocalizedSavedMap|suspendSavedMap'
JarvisPhone. Aceitação: ios-build.yml (111 casos de scripts/vida-real-tests.txt)
e xtool-phone.yml ui_only=true no mesmo SHA, macOS/rede GitHub, limites 20/25min.
O alinhamento real ainda exige teste no iPhone; não há promessa de maior acurácia
sem medi-la. Câmera 1× e conversa corrigida na 57 permanecem.

Revisão adicional de precisão na 58: live.walls.prefix(8) podia conter apenas
fragmentos coplanares de uma parede. structuralWalls remove duplicatas próximas
antes do limite (normais até ~5°, distâncias dos dois planos <8cm); paredes
opostas continuam distintas. Pontos e limiares de aceitação do encaixe permanecem.
O piso agora usa a mediana de âncoras classificadas como floor quando disponíveis,
com fallback para triângulos da malha, excluindo NaN/Inf. Não há nova inferência por
quadro. TEST-LIDAR-FRAGMENTS-058 cobre 12 fragmentos antes de um canto e exige
encaixe métrico; TEST-LIDAR-FLOOR-058 cobre 2.000 triângulos enviesados e âncoras de
piso, fallback e entradas inválidas. Esta evidência sintética não mede a precisão
em centímetros do quarto real.

## Revisão 59 — um espaço, gestos e HUD de alvos

Base instalada: 122839c4e9824a52c080288393334543f522f05c (58), 111 testes.
A pesquisa de APIs está em APIS_VIDA_REAL_20261210.md; não integra chamadas novas.
Contrato visual: HUD_VIDA_REAL_59.md, 390x844 e 820x400. Vários objetos rastreados
automaticamente, cada um com linha e box de atributos disponíveis. Sem mira fixa
central, eye tracking ou clique para iniciar. Até quatro boxes por olho no VR,
seis no celular; marcas compactas para os outros alvos, sem pedir troca de modo.
Carrossel de modos removido da entrada. Ajustes ficam recolhidos. Comandos de
ferramenta ainda definem o foco de mão; perguntas de identificação não trocam esse
foco nem reiniciam a sessão/mapa. Voz define o instrumento no engine compartilhado.

AirStringBoard → RealLifeEngine.ambientHand → WallARController/RealLifeOverlay:
pinça em espaço livre cria uma corda ao esticar/soltar; pinça numa corda toca.
Mão já segurando janela/objeto tem prioridade; corda mantém propriedade até soltar.
Gaps, mão perdida e modo bloqueado cancelam sem nota/criação. Coordenadas de
corda são do visor nesta versão, não âncoras métricas do quarto.

RealLifeFrameProcessor continua detecção em todos os focos. Ferramentas de mão
reduzem frequência para 1 Hz e dispensam enriquecimento pesado até uma consulta;
relocalização/captura LiDAR preservam a suspensão da 58. Cores/metadados anteriores
são retidos só pelo rastreador já existente, sem identidade persistente inventada.
A consulta de ano segue apenas explícita; nenhum teste gasta a API real de placa.
CarVisualAnnouncement marca pedidos explícitos, que compartilham a fila de voz
sem ficar eternamente esperando o fim da escuta contínua.

Dependências verificáveis: rg 'AirStringBoard|ambientHand|capturesHands|identifiesObjects|RealLifeScannerHUD|requested' JarvisPhone.
Aceitação: ios-build.yml com scripts/vida-real-tests.txt (116 casos) e
xtool-phone.yml ui_only=true no mesmo SHA. macOS/rede GitHub; limites 20/25min.
Cinco testes novos cobrem criar/tocar sem modo, conflito/perda da mão, preservar
ferramenta/mundo durante perguntas, alvo/box nos limites e capturas reais do HUD
em celular/VR (vazio, parcial, confirmado, pausado, erro, leitura). Fotografias
públicas e metadados sintéticos de layout; não representam a câmera do usuário.
Sem mudança de pesos, sem benchmark de novas APIs, sem integração de som nesta
revisão. Precisão de mão, conforto e áudio no aparelho ainda exigem validação física.
