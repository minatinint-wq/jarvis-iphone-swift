# Materiais reais em AR · revisão 67

`SurfaceMaterials67` busca texturas públicas da Poly Haven e carrega mapas PBR em até 1K. A biblioteca usa `GET https://api.polyhaven.com/assets?type=textures` e `GET /files/{id}`, sem conta, token ou geração por IA. A interface identifica a fonte e oferece um link para o material. Os arquivos da biblioteca são CC0; a API exige crédito e User-Agent próprio.

Voz: `parede de metal`, `piso de pedra`, `material madeira`, `buscar material mármore`, `aplicar material 1` (até 6), `remover material da parede`, `remover material do piso`, `abrir materiais`. A busca apresenta opções; o comando aplicar escolhe o número. Os comandos recusam frases negadas. Sinônimos comuns em português são traduzidos localmente para nomes/tags da biblioteca. Outras buscas usam os nomes em inglês. Não há substituição por texturas inventadas quando a rede falha.

## Contrato da integração de cena

- Instanciar `@StateObject`/propriedade observada `SurfaceMaterials67`; montar `SurfaceMaterialsHUD67(materials:)` no HUD existente. O modo compacto padrão só informa estado, opções numeradas e crédito, sem outro menu; a seleção fica na central projetada existente ou na voz. O formulário completo é opcional, via `compact: false`, para configurações fora do VR.
- O roteador pode consultar `SurfaceMaterialCommand67.parse(text)` sem efeitos e encaminhar texto a `handle(_:)`.
- `onApply: (SurfaceMaterialReady67, SurfaceMaterialTarget67) -> Bool` recebe imagens verificadas. Retornar `true` somente depois de aplicar na superfície. Se retornar `false`, `onDeferred: (SurfaceMaterialReady67, SurfaceMaterialTarget67) -> Void` permite à cena armar o apontar/dwell. `ready` retém a escolha; depois do apontar, chamar `confirmApplication(_:)`. Ao sair do AR, chamar `suspend()` e cancelar o apontar pendente no dono da cena; isso cancela downloads sem apagar o cache.
- `onRemove: (SurfaceMaterialTarget67) -> Void` remove somente a aplicação do alvo. Cancelamento troca o identificador da geração para impedir aplicação tardia após remover.
- `ready.apply(to:mapping:tileMetres:)` altera apenas a geometria do nó explicitamente escolhido; nunca percorre filhos ou altera oclusores. Preserva elementos/índices da malha e seus vãos. `.existingMetreUV` é a opção preferida para patches que já possuem coordenadas métricas. `.wallXY` e `.floorXZ` geram UV em metros para superfícies locais alinhadas a esses eixos, incluindo escala mundial. Paredes arbitrárias devem fornecer UV conforme a base tangente da própria parede.
- `makeMaterial(tileMetres:)` está disponível para código que já constrói a malha selecionada. A dimensão física da biblioteca vem em milímetros e determina a repetição por metro. Na ausência de dimensão válida, usa 1 m. Uma escala explícita é limitada a 5 cm–10 m.

`WallARController.paintGeometry` já produz UV x/z em metros; `LiveWallEffect.extract` usa x/y em metros. `ScannedRoomWall.paint` usa a projeção na tangente da parede em metros e já recorta por índices. A integração deve usar esses patches e conservar sua política de abertura, oclusão, rastreamento e âncoras. Não aplicar no nó raiz do scan, que também tem função de colisão/oclusão. Para piso é necessário escolher apenas faces/superfícies confirmadas como piso. Sem alvo confirmado, manter o material pronto e informar a necessidade de reconhecer a superfície. O serviço não pressupõe LiDAR nem cria retângulos ou caixas sobre superfícies desconhecidas.

## Download, renderização e privacidade

O catálogo é pesquisado no aparelho: nem a frase da busca é enviada. As únicas solicitações são metadados e arquivos de assets públicos. Câmera, scan, coordenadas e malhas do quarto nunca são enviados. Não há requisição no laço de frames.

O cache em `Library/Caches/PolyHaven67` tem limite de 96 MiB e poda por uso. Metadados expiram em 24 horas, com cópia anterior disponível offline. Cada download é limitado a 8 MiB, verifica tamanho real, HTTPS, domínio, checksum MD5 quando fornecido e dimensões de imagem até 1024×1024. Arquivos de imagem são baixados em sequência para limitar pressão de memória/rede. Só há imagens da escolha atual em memória. O serviço exige cor; normal OpenGL, rugosidade e metalness são opcionais quando o asset os oferece. Nunca usa normal DirectX como OpenGL, deslocamento, tesselação, GLB ou modelos de alta resolução.

Os materiais usam iluminação física, repetição e mipmaps. O aspecto final depende da iluminação/probes que a cena já fornece; este módulo não cria luzes nem promete reflexos reais de superfícies fora da câmera.

## Validação e fontes

`SurfaceMaterials67Tests.swift` cobre parsing/negação, catálogo atual e dimensões, busca local limitada, ordem estável, escolha de 1K, rejeição de normal DirectX, domínio/tamanho e preservação dos elementos da malha com repetição métrica. A execução de XCTest depende do ambiente iOS; a integração e o comportamento no aparelho devem ser validados pelo responsável pelo build.

Esquema e respostas consultados em 2026-12-11: [API oficial](https://polyhaven.com/our-api), [OpenAPI oficial](https://github.com/Poly-Haven/Public-API/blob/master/swagger.yml), [termos](https://github.com/Poly-Haven/Public-API/blob/master/ToS.md), [metadados wood_floor_deck](https://api.polyhaven.com/info/wood_floor_deck), [arquivos wood_floor_deck](https://api.polyhaven.com/files/wood_floor_deck). A API real confirmou `Diffuse`, `nor_gl`, `Rough`, resoluções por chave e dimensões em mm; `metal_plate_02` confirmou `Metal`.
