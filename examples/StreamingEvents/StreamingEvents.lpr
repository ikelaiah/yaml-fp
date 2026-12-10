program StreamingEvents;

(* The event API: reads a large document without building a tree, then
   reformats text by passing events straight from the parser to the emitter.

   Output (timing varies):
     events: 180,000 scalars, 40,001 collections, depth 3
     total price: 200020000.00
     read 1.3 MB in 0.41 s
     reformatted:
     name: app
     ports: [80, 443]
     env: {DEBUG: "1"} *)

{$mode objfpc}{$H+}

uses
  SysUtils, Math, YAML.Parser, YAML.Emitter;

{ A sequence of ACount small mappings, built in memory }
function BuildInput(ACount: Integer): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to ACount do
    Result := Result + Format('- id: %d' + #10 + '  name: item %d' + #10 + '  price: %d.5' + #10 +
      '  tags: [new, sale]' + #10, [I, I, I]);
end;

var
  Input: string;
  Parser: TYAMLParser;
  Event: TYAMLEvent;
  Scalars, Collections, Depth, MaxDepth, Code: Integer;
  Price, Total: Double;
  PriceNext: Boolean;
  Started: QWord;
begin
  Input := BuildInput(20000);
  Scalars := 0;
  Collections := 0;
  Depth := 0;
  MaxDepth := 0;
  Total := 0;
  PriceNext := False;

  Started := GetTickCount64;
  Parser := TYAMLParser.Create(Input);
  try
    repeat
      Event := Parser.Next;
      case Event.Kind of
        yevScalar:
          begin
            Inc(Scalars);
            { The value after a 'price' key }
            if PriceNext then
            begin
              Val(Event.Value, Price, Code);
              Total := Total + Price;
              PriceNext := False;
            end
            else
              PriceNext := Event.Value = 'price';
          end;
        yevSequenceStart, yevMappingStart:
          begin
            Inc(Collections);
            Inc(Depth);
            MaxDepth := Max(MaxDepth, Depth);
          end;
        yevSequenceEnd, yevMappingEnd:
          Dec(Depth);
      end;
    until Event.Kind = yevStreamEnd;
  finally
    Parser.Free;
  end;

  WriteLn(Format('events: %.0n scalars, %.0n collections, depth %d', [Scalars * 1.0, Collections * 1.0, MaxDepth]));
  WriteLn(Format('total price: %.2f', [Total]));
  WriteLn(Format('read %.1f MB in %.2f s', [Length(Input) / 1e6, (GetTickCount64 - Started) / 1000]));

  { Events in, events out: tidy spacing, same styles }
  WriteLn('reformatted:');
  Write(EmitYAMLEvents(ParseYAMLEvents('name:   app' + #10 + 'ports: [ 80,443 ]' + #10 + 'env: {DEBUG: "1"}' + #10)));
end.
