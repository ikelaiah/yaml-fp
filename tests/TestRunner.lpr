program TestRunner;

{$mode objfpc}{$H+}{$J-}

uses
  Classes, consoletestrunner, TestCaseYAML, TestCaseScanner, TestCaseParser,
  TestCaseComposer, TestCaseEmitter, TestCaseUsability, TestCaseJSON;

var
  Application: TTestRunner;

begin
  Application := TTestRunner.Create(nil);
  Application.Initialize;
  Application.Title := 'yaml-fp Test Runner';
  Application.Run;
  Application.Free;
end.
