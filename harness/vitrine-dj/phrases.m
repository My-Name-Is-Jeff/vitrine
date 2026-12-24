// Requests in the languages of SGDJPhrases.m, each with what is to be understood. All of them are made up.
#import "phrases.h"
#import "Shared/VitrineDJ/SGDJRequest.h"

static int sFailed;
#define CHECK(ok, ...) do { BOOL ok_ = (ok); if (!ok_) sFailed++; printf("%s  ", ok_ ? "ok  " : "FAIL"); printf(__VA_ARGS__); printf("\n"); } while (0)

static NSString *understood(NSString *ask, NSArray *languages) {
    SGDJRequest *r = SGDJReadIn(ask, languages);
    NSMutableArray *parts = [NSMutableArray array];
    if (r.queue) [parts addObject:@"queue"];
    if (r.again) [parts addObject:@"again"];
    if (r.liked) [parts addObject:@"liked"];
    if (r.playing) [parts addObject:@"this"];
    if (r.kind) [parts addObject:@[@"", @"familiar", @"new", @"", @"popular"][r.kind.unsignedIntegerValue]];
    if (r.change) [parts addObject:@"more"];
    else if (r.mood) [parts addObject:@"mood"];
    if (r.like) [parts addObject:@"like"];
    if (r.words) [parts addObject:r.words];
    if (r.without) [parts addObject:[@"without " stringByAppendingString:r.without]];
    return parts.count ? [parts componentsJoinedByString:@" "] : @"anything";
}

int DJPhraseChecks(void) {
    NSDictionary<NSString *, NSArray<NSArray<NSString *> *> *> *all = @{
        @"es": @[@[@"Algo nuevo", @"new"], @[@"pon algo nuevo", @"new"], @[@"música que no conozca", @"new"], @[@"mis favoritas", @"familiar"], @[@"canciones que conozco", @"familiar"], @[@"los éxitos del momento", @"popular"],
                 @[@"pon música", @"anything"], @[@"sorpréndeme", @"anything"], @[@"canciones que me gustan", @"liked"], @[@"algo como esto", @"this"], @[@"más como esta canción", @"this"],
                 @[@"reggaetón sin Bad Bunny", @"reggaetón without Bad Bunny"], @[@"sin Bad Bunny", @"without Bad Bunny"], @[@"todo menos Drake", @"anything without Drake"], @[@"algo nuevo pero sin Drake", @"new without Drake"],
                 @[@"más tranquilo", @"more tranquilo"], @[@"algo más movido", @"more movido"], @[@"más Shakira", @"Shakira"], @[@"canciones de Rosalía", @"Rosalía"], @[@"algo como Radiohead", @"like Radiohead"], @[@"música parecida a Soda Stereo", @"like Soda Stereo"],
                 @[@"¿puedes poner algo de jazz, por favor?", @"jazz"], @[@"jazz sin letra", @"jazz instrumental"], @[@"música triste", @"mood música triste"], @[@"pon Hello en la cola", @"queue Hello"], @[@"añade esta canción a la cola", @"queue again"],
                 @[@"rock de los 80", @"rock de los 80"], @[@"canciones de los 80", @"canciones de los 80"], @[@"canciones de amor", @"mood amor"], @[@"songs like Radiohead", @"like Radiohead"], @[@"something new", @"new"], @[@"hey dj play some Drake", @"Drake"]],
        @"pt": @[@[@"algo novo", @"new"], @[@"toca uma música que eu não conheço", @"música que eu não conheço"], @[@"músicas que eu conheço", @"familiar"], @[@"as mais tocadas", @"popular"], @[@"toca uma música", @"anything"], @[@"músicas curtidas", @"liked"],
                 @[@"algo assim", @"this"], @[@"algo parecido com essa música", @"this"], @[@"funk sem Anitta", @"funk without Anitta"], @[@"tudo menos sertanejo", @"anything without sertanejo"], @[@"algo mais calmo", @"more calmo"], @[@"mais animada", @"more animada"],
                 @[@"músicas da Anitta", @"Anitta"], @[@"algo tipo Coldplay", @"like Coldplay"], @[@"toca um pouco de samba, por favor", @"samba"], @[@"jazz sem voz", @"jazz instrumental"], @[@"coloca Hello na fila", @"queue Hello"], @[@"coloca essa música na fila", @"queue again"]],
        @"fr": @[@[@"quelque chose de nouveau", @"new"], @[@"mets-moi de la nouvelle musique", @"new"], @[@"des chansons que je connais", @"familiar"], @[@"les tubes du moment", @"popular"], @[@"mets de la musique", @"anything"], @[@"mes titres likés", @"liked"],
                 @[@"quelque chose comme ça", @"this"], @[@"encore des chansons comme celle de Stromae", @"like celle de Stromae"], @[@"du rap sans Booba", @"rap without Booba"], @[@"tout sauf du rap", @"anything without du rap"], @[@"pas de Drake", @"without Drake"],
                 @[@"plus calme", @"more calme"], @[@"quelque chose de plus rythmé", @"more rythmé"], @[@"des chansons de Stromae", @"Stromae"], @[@"chansons d’Angèle", @"Angèle"], @[@"dans le style de Daft Punk", @"like Daft Punk"], @[@"tu peux mettre du jazz s’il te plaît", @"jazz"],
                 @[@"jazz sans paroles", @"jazz instrumental"], @[@"ajoute Hello à la file d’attente", @"queue Hello"], @[@"mets Hello ensuite", @"queue Hello"], @[@"chansons des années 80", @"chansons des années 80"]],
        @"de": @[@[@"etwas Neues", @"new"], @[@"spiel mal was Neues", @"new"], @[@"Musik, die ich nicht kenne", @"new"], @[@"Songs, die ich kenne", @"familiar"], @[@"die aktuellen Hits", @"popular"], @[@"was gerade beliebt ist", @"popular"], @[@"spiel Musik", @"anything"], @[@"überrasch mich", @"anything"],
                 @[@"meine Lieblingssongs", @"liked"], @[@"mehr davon", @"this"], @[@"etwas wie das hier", @"this"], @[@"Hip-Hop ohne Drake", @"Hip-Hop without Drake"], @[@"alles außer Schlager", @"anything without Schlager"], @[@"kein Drake", @"without Drake"],
                 @[@"etwas Ruhigeres", @"more ruhig"], @[@"fröhlicher bitte", @"more fröhlich"], @[@"schnellere Musik", @"more schnell"], @[@"Songs von Peter Fox", @"Peter Fox"], @[@"etwas wie Radiohead", @"like Radiohead"], @[@"mach mal Jazz an", @"Jazz"], @[@"ich will Jazz hören", @"Jazz"],
                 @[@"Jazz ohne Gesang", @"Jazz instrumental"], @[@"setz Hello auf die Warteschlange", @"queue Hello"], @[@"spiel als Nächstes Hello", @"queue Hello"], @[@"Lieder zum Tanzen", @"mood Lieder zum Tanzen"], @[@"Songs aus den 80ern", @"Songs aus den 80ern"]],
        @"it": @[@[@"qualcosa di nuovo", @"new"], @[@"canzoni che non conosco", @"new"], @[@"le mie canzoni preferite", @"familiar"], @[@"i successi del momento", @"popular"], @[@"metti un po’ di musica", @"anything"], @[@"brani che mi piacciono", @"liked"], @[@"qualcosa di simile", @"this"],
                 @[@"altre canzoni come questa", @"this"], @[@"rap senza Fedez", @"rap without Fedez"], @[@"tutto tranne il rap", @"anything without il rap"], @[@"più tranquillo", @"more tranquillo"], @[@"qualcosa di più movimentato", @"more movimentato"], @[@"canzoni di Mina", @"Mina"],
                 @[@"qualcosa come i Coldplay", @"like i Coldplay"], @[@"metti del jazz per favore", @"jazz"], @[@"jazz senza parole", @"jazz instrumental"], @[@"aggiungi Hello alla coda", @"queue Hello"], @[@"canzoni degli anni 80", @"canzoni degli anni 80"]],
        @"ja": @[@[@"何か新しい曲", @"new"], @[@"新しい曲をかけて", @"new"], @[@"知らない曲が聴きたい", @"new"], @[@"いつもの曲", @"familiar"], @[@"知っている曲を流してください", @"familiar"], @[@"人気の曲", @"popular"], @[@"何か曲をかけて", @"anything"], @[@"おまかせ", @"anything"], @[@"お気に入りの曲", @"liked"],
                 @[@"この曲みたいな曲", @"this"], @[@"もっとこういう感じの曲", @"this"], @[@"ヒップホップ、Drakeなしで", @"ヒップホップ without Drake"], @[@"Drake以外のヒップホップ", @"ヒップホップ without Drake"], @[@"ジャズ以外", @"without ジャズ"], @[@"もっと静かな曲", @"more 静か"], @[@"もう少し明るく", @"more 明るい"],
                 @[@"あいみょんの曲", @"あいみょん"], @[@"YOASOBIみたいな曲", @"like YOASOBI"], @[@"ジャズをかけて", @"ジャズ"], @[@"歌詞なしのジャズ", @"インストゥルメンタルジャズ"], @[@"Helloをキューに追加して", @"queue Hello"], @[@"次はHelloをかけて", @"queue Hello"], @[@"この曲をキューに追加", @"queue again"], @[@"90年代の邦ロック", @"90年代の邦ロック"]],
    };
    for (NSString *language in [all.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSUInteger right = 0;
        for (NSArray<NSString *> *one in all[language]) {
            NSString *got = understood(one[0], @[@"en", language]);
            BOOL ok = [got isEqualToString:one[1]] || [one[1] isEqualToString:[@"anything " stringByAppendingString:got]];
            if (ok) right++;
            else printf("      \"%s\" wants %s, got %s\n", one[0].UTF8String, one[1].UTF8String, got.UTF8String);
        }
        CHECK(right == all[language].count, "%lu of %lu requests in %s are understood", (unsigned long)right, (unsigned long)all[language].count, language.UTF8String);
    }
    NSArray *spanish = @[@"es-MX", @"en-US"];
    CHECK([SGDJReadIn(@"Sin Bandera", spanish).title isEqualToString:@"Sin Bandera"] && [SGDJReadIn(@"pon Sin Ti", spanish).title isEqualToString:@"pon Sin Ti"], "a name that begins like a request is looked up as one first");
    CHECK([SGDJReadIn(@"reggaeton sin Bad Bunny", @[@"en-US"]).words isEqualToString:@"reggaeton sin Bad Bunny"], "a language that the listener does not use is not guessed");

    SGDJFound *(^list)(NSString *) = ^(NSString *name) { SGDJFound *one = [SGDJFound new]; one.uri = [@"spotify:playlist:" stringByAppendingString:name]; one.name = name; return one; };
    SGDJHearing *(^heard)(NSString *, NSArray *, NSArray *) = ^(NSString *ask, NSArray *languages, NSArray *found) { SGDJHearing *h = [SGDJHearing new]; h.request = SGDJReadIn(ask, languages); h.found = found; return h; };
    SGDJChoice *rock = SGDJBest(heard(@"90年代の邦ロック", @[@"ja"], @[list(@"ロック名曲"), list(@"90年代 邦ロック ベスト")]), nil);
    CHECK(!rock.loose && [rock.name isEqualToString:@"90年代の邦ロック"] && [rock.sources isEqual:@[@"spotify:playlist:90年代 邦ロック ベスト"]], "a playlist fits Japanese words that have no spaces between them");
    SGDJChoice *eighties = SGDJBest(heard(@"rock de los 80", spanish, @[list(@"80s Rock"), list(@"Rock 90s")]), nil);
    CHECK(!eighties.loose && [eighties.sources isEqual:@[@"spotify:playlist:80s Rock"]], "\"los 80\" fits a playlist of the 80s");
    SGDJFound *band = [SGDJFound new];
    band.uri = @"spotify:artist:b"; band.name = @"Sin Bandera";
    CHECK(SGDJTitled(@"Sin Bandera", @[band]).heard == SGDJHeardArtist, "an artist who is called what was typed is found too");
    return sFailed;
}
