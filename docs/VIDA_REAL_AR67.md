# Revisão 67 — Vida Real avançado

Implementação de 11/12/2026. Verificação nativa e validação física são etapas distintas.
Não afirmar que o iPhone foi atualizado antes da confirmação do instalador.

## Comandos no espaço existente

| Recurso | Voz ou texto | Operação |
|---|---|---|
| Áudio espacial | `som espacial`, `tocar chuva`, `parar som`, `silenciar sons do ambiente` | Chuva e portal procedurais locais; som de portal segue sua âncora real; personagens usam emissores nas suas posições. Fones favorecem a percepção de direção. |
| Biblioteca sonora | `buscar som de chuva`, `tocar som 1`, `repetir som` | Busca CC0 no Freesound; originais não são enviados ou publicados. Prévias são convertidas para mono para espacialização e ficam em cache limitado. |
| Tradução simultânea ao AR | `tradução contínua`, `traduzir para inglês`, `ler tradução`, `parar tradução` | OCR estabilizado, máximo oito trechos por lote, cache da sessão, quatro etiquetas por olho. Não muda a ferramenta, nem abre outra câmera. |
| Idiomas locais | `preparar tradução offline` | Prepara inglês e destino escolhido (português como origem quando destino é inglês). O iOS pode exigir autorização para o primeiro download. Outros pares dependem dos idiomas instalados. |
| Lugares próximos | `onde tem água`, `farmácia perto`, `banheiro perto`, `cafés próximos`, `carregador elétrico perto` | Pontos cadastrados no OSM em até 1,5 km; três resultados do subconjunto recebido, distância e fonte. Não inventa o horário de funcionamento. |
| Rota para resultado | `ir para o primeiro lugar` | Usa a coordenada exata do resultado no guia MapKit existente. Cálculo da rota pode precisar de internet. |
| Ambiente | `painel ambiental`, `qualidade do ar`, `índice UV`, `como está o vento` | Vento a 10 m, UV horário e estimativas CAMS globais de AQI/PM2,5. |
| Atualização ambiental | `ativar painel ambiental automático`, `parar atualização ambiental` | Atualiza no máximo a cada 15 minutos, somente durante o uso. Cache regional limitado, com data e indicação de cópia antiga. |
| Materiais | `parede de metal`, `piso de pedra`, `buscar material madeira`, `aplicar material 1` | Biblioteca Poly Haven, arquivos até 1K, escala real do material e mapas de cor/normal OpenGL/rugosidade/metal. Depois de escolher, apontar o indicador por dois segundos. |
| Remover material | `remover material da parede`, `remover material do piso` | Remove apenas a aplicação pedida. |
| Capacidades reais | `compatibilidade AR` | Consulta suporte a profundidade, reconstrução, oclusão e rastreamento; não presume que qualquer iPhone 13 tenha LiDAR. |

Escolhas de material e som aparecem na Central → Cenários. Não há um novo menu raiz.
O HUD informa estados; escolhas por voz e o indicador da Central funcionam sem tocar no telefone.

## Preparação necessária

- Freesound: chave pessoal em Meu iPhone → Configuração → Sons do ambiente AR.
  Armazenada no Keychain do dispositivo, nunca no repositório ou em logs.
  A busca remota fica indisponível sem chave, com aviso no HUD; sons locais continuam disponíveis.
- Tradução: iOS 18 ou posterior para a API integrada; primeiro download dos idiomas
  pode abrir uma autorização do sistema. Não é possível autorizar silenciosamente pelo app.
- OSM/Open-Meteo/Poly Haven: chamadas HTTPS durante consultas/downloads; reutilização
  local dos resultados ou arquivos guardados. A primeira consulta de um local ou
  material novo não funciona sem conectividade.
- Esta versão traduz texto visto pela câmera. Legendas contínuas da conversa e
  diarização de várias pessoas não foram implementadas nesta entrega.

## Compatibilidade com AR avançado

| Recurso | Base técnica / dificuldade | Restrição prática |
|---|---|---|
| Mesmo HUD nos dois olhos | Compositor Metal existente; integração média | O visor replica a câmera de passagem, não gera visão estereoscópica física. |
| Som no mundo | SceneKit, um único renderizador de áudio; média | Renderizadores da janela/portal e dos olhos ficam sem saída sonora para evitar duplicação. Interrupções suspendem os sons. |
| Materiais em paredes e pisos | Malha classificada quando disponível; alta | Faces incertas e aberturas não são preenchidas por retângulos. Sem malha, usa apenas plano explicitamente classificado ou parede previamente medida. |
| Oclusão do corpo | personSegmentationWithDepth consultada em runtime; média | Suporte não implica silhueta perfeita: luz, dedos próximos, movimento e calor ainda exigem ensaio no aparelho. |
| Dados da rua sobre o mundo | GPS + catálogo; média | Cartão de proximidade não é âncora na fachada. Direção só com norte verdadeiro e referencial de câmera validado; sem isso, mostra distância. |
| Qualidade do ar | CAMS global; baixa | Grade aproximada de 45 km no Brasil. Não mede o ar do quarto nem de uma rua. Pólen europeu não é apresentado como informação brasileira. |
| Tradução sobre texto | Vision + Translation, mesma sessão; média | Etiquetas seguem OCR, sem garantir alinhamento pixel a pixel ou preenchimento do fundo original. |
| Persistência de novos materiais | Cache de arquivos implementado; alta para poses | Texturas baixadas permanecem; as novas aplicações não são serializadas para recuperação após encerrar o processo. Não prometer persistência dessas âncoras entre lançamentos. |

O trabalho de rede e preparação de áudio usa tarefas/atores. A síntese de som não
ocupa a thread de renderização. A inferência/OCR é limitada durante tradução e
gestos; no máximo dois emissores do ambiente. Não há geração de imagens/3D por quadro.

## Próximos experimentos de maior complexidade

1. **Marcador visual discreto para retomar a sala.** Uma imagem de referência com
   tamanho conhecido fornece confirmação adicional da pose dentro do world tracking.
   Dificuldade média; não promete reconhecer toda a casa usando GPS ou um GLB sem registro.
2. **Som abafado por paredes.** Raios contra a malha física modulam filtro/volume.
   Dificuldade média/alta; depende de geometria suficientemente completa, não apenas da posição GPS.
3. **Materiais persistentes no scan registrado.** Salvar identificação da superfície,
   material e coordenadas métricas com a sessão. Dificuldade alta; validar registro,
   recortes e invalidação quando móveis ou a geometria mudarem.
4. **Tradução com substituição do fundo.** Rastreamento de quadriláteros e máscara
   estável antes de reconstruir o fundo. Dificuldade alta; textos novos ou parcialmente
   ocultos não devem ficar colados na posição anterior.
5. **Pacotes de local preparados no Wi-Fi.** Lugares, materiais e efeitos favoritos
   para um destino, com orçamento de armazenamento e expiração. Dificuldade média.
6. **Interações por superfície.** Piso, madeira e metal acionam sons/efeitos locais
   diferentes; material deve ser confirmado pelo usuário ou por evidência suficiente.
   Dificuldade média; aparência visual não comprova composição física.

Não migrar renderizador nesta entrega: o app atual depende de SceneKit/ARKit e de
um compositor Metal próprio. Migração deve ter medição de FPS, mão, consumo e
recuperação de mapas antes de substituir uma implementação que já funciona.

## Fontes verificadas

- [ARKit: capacidades](https://developer.apple.com/documentation/arkit/arworldtrackingconfiguration)
- [Profundidade depende do hardware](https://developer.apple.com/documentation/arkit/displaying-a-point-cloud-using-scene-depth)
- [Oclusão de pessoas](https://developer.apple.com/documentation/arkit/occluding-virtual-content-with-people)
- [Áudio e ouvinte SceneKit](https://developer.apple.com/documentation/scenekit/scnscenerenderer/audiolistener)
- [Preparar idiomas](https://developer.apple.com/documentation/translation/translationsession/preparetranslation())
- [Freesound API](https://freesound.org/docs/api/overview.html)
- [Poly Haven API e atribuição](https://polyhaven.com/our-api)
- [Overpass](https://wiki.openstreetmap.org/wiki/Overpass_API)
- [Open-Meteo: qualidade do ar](https://open-meteo.com/en/docs/air-quality-api)
- [ARKit: qualidade do rastreamento e relocalização](https://developer.apple.com/documentation/arkit/managing-session-life-cycle-and-tracking-quality)
- [Imagens de referência no world tracking](https://developer.apple.com/documentation/arkit/detecting-images-in-an-ar-experience)

## Validação pendente no iPhone / VR Box

Ouvir direção ao girar a cabeça; comparar fala + efeito com microfone ligado;
interromper por chamada/Siri e retornar; conferir tradução com idiomas baixados;
pedir uma consulta sem internet e observar o rótulo de cache antigo; confirmar
escala dos materiais e recortes nas portas; repetir aplicação após alterar os
pontos da parede; verificar corpo/mão nos dois olhos e calor após uso prolongado.
