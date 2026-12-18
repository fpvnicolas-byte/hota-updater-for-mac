# HOTA Updater para Mac

App não oficial, gratuito e de código aberto para macOS que atualiza o firmware dos carregadores de bateria HOTA da linha D6. O atualizador oficial (HTLoader) só roda no Windows; este app faz o mesmo direto no Mac, sem driver e sem máquina virtual.

[Read in English](README.md)

> **Projeto não oficial.** Sem vínculo, endosso ou suporte da Shenzhen HOTA Technology. "HOTA" é marca deles e aparece aqui só para indicar com quais carregadores o app funciona. Gravar firmware sempre envolve algum risco. O uso é por sua conta e risco; veja [Aviso legal](#aviso-legal).

## Situação

| Carregador | Download do firmware | Testado em aparelho real |
|---|---|---|
| D6 Pro | sim | **Sim**: uma unidade, atualizada de 1.0.52 para 1.0.53 |
| D6 | sim | Não |
| D6+ | sim | Não |
| D6 Ultra | sim | Não |

Os quatro modelos usam o mesmo protocolo de atualização e seus arquivos de firmware têm cabeçalhos idênticos, então a expectativa é que o app funcione em todos, mas só o D6 Pro foi de fato gravado com ele. Se você testar outro modelo, abra uma issue contando o resultado, tenha dado certo ou não.

Carregadores vendidos com outras marcas que, segundo relatos, usam o mesmo hardware (por exemplo Hobbymate) não foram testados.

## O que o app faz

- Detecta o carregador ao conectar o cabo USB e mostra a versão de firmware instalada.
- Baixa o firmware mais recente do modelo escolhido, direto da página oficial de suporte da HOTA.
- Confere os dois CRC do arquivo antes de liberar a gravação.
- Grava com barra de progresso: apaga, grava, verifica e reinicia.
- Também aceita um arquivo `.prg` que você já tenha (por exemplo, para voltar a uma versão anterior).

## O que o app não faz

- Não inclui nem redistribui firmware ou software da HOTA. O firmware é baixado do site da HOTA na hora em que você pede.
- Não modifica, desbloqueia nem altera o firmware. Envia o arquivo oficial ao carregador sem mudanças.
- Não coleta nada. Os únicos acessos à rede são ao `hota-exp.com`, para achar e baixar o firmware. A única coisa guardada no seu Mac é o modelo de carregador escolhido.

## Leia antes de gravar

1. **Escolha o modelo exato do seu carregador.** O carregador só informa a família ("D6 Series"), não o modelo exato, e os arquivos de firmware do D6, D6 Pro, D6+ e D6 Ultra não se distinguem pelo cabeçalho. Nem este app nem a ferramenta oficial conseguem impedir que você envie, por exemplo, o firmware do D6 Pro para um D6 comum. A sua escolha no menu de modelo é a única proteção, e ninguém aqui sabe o que um firmware de modelo errado faz com o carregador.
2. **Não tire o USB nem a energia durante a gravação.** Leva cerca de um minuto.
3. **Desconecte todas as baterias** do carregador antes de começar.
4. Se o app avisar que o arquivo é *mais antigo* que a versão instalada, pare e confira o modelo. Esse aviso costuma indicar modelo errado.

Se a gravação for interrompida, o bootloader do carregador fica numa área separada da memória e deve continuar funcionando, então a expectativa é que baste entrar no modo de atualização de novo e repetir. Esse caminho de recuperação não foi testado.

## Requisitos

- macOS 13 (Ventura) ou mais novo
- Cabo micro USB **de dados** (cabos só de carga não funcionam)
- Xcode ou as Command Line Tools do Xcode, para compilar o app

Ainda não há download pronto. Por enquanto você compila o app, o que leva um comando.

## Compilar

```bash
git clone https://github.com/fpvnicolas-byte/hota-updater-for-mac.git
cd hota-updater-for-mac
./build_app.sh
open "dist/HOTA Updater.app"
```

O script gera `dist/HOTA Updater.app` e `dist/HOTA-Updater.dmg`.

- Com o Xcode completo selecionado, a build sai universal (Apple Silicon e Intel). Só com as Command Line Tools, sai apenas para o processador do seu Mac. O script informa qual das duas você obteve.
- Um app compilado por você abre normalmente no seu próprio Mac. Se você enviar o DMG para outra pessoa, o macOS bloqueia a primeira abertura, a menos que o app esteja assinado com um Apple Developer ID e notarizado. `SIGN_ID="Developer ID Application: Seu Nome (TEAMID)" ./build_app.sh` assina, e o script então mostra os comandos de notarização.

## Como atualizar o carregador

1. Abra o **HOTA Updater** e escolha o modelo do carregador. O app baixa o firmware mais recente dele.
2. Ligue o carregador normalmente e conecte a porta micro USB da lateral ao Mac. O app mostra a versão instalada e diz se existe uma mais nova.
3. Se houver versão nova, coloque o carregador no modo de atualização:
   1. Desligue o carregador da energia. Deixe o cabo USB conectado e o app aberto.
   2. Segure o botão **CH** e ligue a energia de novo.
   3. A tela fica apagada no modo de atualização. Isso é normal.
4. O app passa a mostrar o botão **Atualizar**. Clique, confirme e espere terminar.
5. O carregador reinicia sozinho e o app mostra a versão nova.

A ordem importa: USB conectado e app aberto *antes* de ligar com o CH pressionado. O bootloader só fica ativo se um computador conversar com ele logo depois de ligar; sem isso, o carregador segue para o menu normal.

## Limitações conhecidas

- **Só um carregador foi testado** (veja Situação).
- **A detecção de modo se baseia nesse único carregador.** O app decide se está falando com o bootloader ou com o firmware em uso a partir dos números de versão da resposta. A regra bate com o D6 Pro testado; pode estar errada em outros modelos ou versões de bootloader. Se o app mostrar uma versão instalada sem sentido (como 0.0.4), não grave, e abra uma issue com a linha "Resposta bruta" do log.
- A interface está só em português.
- O carregador é identificado pelo ID USB `0483:5750`, que é um ID genérico da STMicroelectronics. Outro aparelho com o mesmo ID pode ser detectado, mas o app só libera a gravação depois de uma resposta válida com fabricante e família compatíveis.

## Como funciona

O bootloader do carregador é um dispositivo USB HID comum, com o qual o macOS conversa sem driver. O protocolo de atualização foi levantado estudando como a ferramenta oficial de Windows se comunica com o carregador, para fins de interoperabilidade. Ele está documentado em [docs/PROTOCOL.md](docs/PROTOCOL.md) (em inglês), para que outras pessoas possam portar para Linux ou para outros modelos da HOTA.

## Como contribuir

Relatos de outros carregadores são a contribuição mais útil. Inclua o modelo do carregador, as versões que o app mostrou, o texto completo do log e o que aconteceu. Pull requests são bem-vindos.

## Aviso legal

Este software é fornecido "como está", sem garantia de qualquer tipo, conforme a [Licença MIT](LICENSE). Os autores não se responsabilizam por danos a carregadores, baterias ou qualquer outra coisa. Atualizar o firmware com uma ferramenta não oficial pode afetar a garantia. Se isso não for aceitável para você, use o HTLoader oficial no Windows.

HOTA e os nomes de seus produtos são marcas do respectivo titular. Este projeto é independente e não tem relação com ele.
