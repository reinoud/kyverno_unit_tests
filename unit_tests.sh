#!/bin/bash

# Local unit tests for Kyverno policies

NOW=$(date)
STARTSECONDS=$(date +%s)
echo "---"
echo "${NOW} Starting ${0} (Kyverno unit tests) in ${PWD}"

for REQUIRED_BIN in sed kyverno yq find mktemp; do
  if ! command -v ${REQUIRED_BIN} >/dev/null 2>&1; then
    echo "Error in ${0}: missing binary '${REQUIRED_BIN}' in PATH"
    echo "exiting with errorlevel 2"
    exit 2
  fi
done

if ! [ -d ./tests ]; then
  echo "Error in ${0}: expecting subdirectory 'tests' in ${PWD}, but not found"
  echo "exiting with errorlevel 3"
  exit 3
fi

TMPDIR=$(mktemp -d)
TESTSUBDIR=./tests/
BASERESOURCES=${TESTSUBDIR}_base_resources.yaml
POLICYDIR=./policies

# check for 'official' or ubuntu version of yq
yq --version | grep 'github.com/mikefarah/yq' >/dev/null 2>&1
if [ $? -eq 0 ]; then # Official
  yq_parse() { yq -i '.items.[]  | explode(.) | split_doc' ${1}; }
  yq_parse_debug1() { cat ${1} | yq 'explode(.)'; }
else # Ubuntu
  yq_parse() { yq -i -y '.items.[]' ${1}; }
  yq_parse_debug1() { cat ${1} | yq -y; }
fi

if ! [ -f ${BASERESOURCES} ]; then
  echo "Error in ${0}: missing file ${BASERESOURCES} in ${PWD}"
  echo "exiting with errorlevel 4"
  exit 4
fi

if ! [ -d ${POLICYDIR} ]; then
  echo "Error in ${0}: missing policydirectory ${POLICYDIR} in ${PWD}"
  echo "exiting with errorlevel 5"
  exit 5
fi

mkdir ${TMPDIR}/policies
echo "copy policies to ${TMPDIR}/policies"
cp -r ${POLICYDIR/*yaml/} ${TMPDIR}

if [ -f ${TMPDIR}/policies/kustomization.yaml ]; then
  rm ${TMPDIR}/policies/kustomization.yaml
fi

for POLICY in $(ls ${TMPDIR}/policies); do
  POLICYNAME=${POLICY%.yaml}
  if ! [ -d ${TESTSUBDIR}/${POLICYNAME} ]; then
    echo "Warning: no testdir found for policy ${POLICYNAME} "
    echo " expected directory ${TESTSUBDIR}/${POLICYNAME}"
  fi

done

OVERALLRESULT=OK

echo "looping over ${TESTSUBDIR} subdirectories.."
for TEST_DIR in $(find ${TESTSUBDIR} -mindepth 1 -type d); do
  echo " - directory: ${TEST_DIR}"
  # remove the './tests/' from the target
  CURPOLICY="${TEST_DIR#${TESTSUBDIR}}"
  TARGET="${TMPDIR}/${CURPOLICY}/${CURPOLICY}-resources.yaml"

  mkdir ${TMPDIR}/${CURPOLICY}

  echo "    * copying tests/_base_resources.yaml to ${TARGET}..."
  cp tests/_base_resources.yaml "${TARGET}"

  if ! [ -f ${TEST_DIR}/_resources.yaml ]; then
    echo "    * Warning: missing file ${TEST_DIR}/_resources.yaml under ${PWD}"
    echo "    !! abandoning tests in ${TEST_DIR}, continuing next test directory"
    continue
  fi

  if ! [ -f ${TEST_DIR}/kyverno-test.yaml ]; then
    echo "    * Warning: missing file ${TEST_DIR}/kyverno-test.yaml under ${PWD}"
    echo "    !! abandoning tests in ${TEST_DIR}, continuing next test directory"
    continue
  fi

  echo "    * copying ${TEST_DIR}/kyverno-test.yaml to ${TMPDIR}/${CURPOLICY} ..."
  cp ${TEST_DIR}/kyverno-test.yaml ${TMPDIR}/${CURPOLICY}/

  echo "    * copy policy ${POLICYDIR}/${CURPOLICY}.yaml to ${TMPDIR}/${CURPOLICY}/ ..."
  cp ${POLICYDIR}/${CURPOLICY}.yaml ${TMPDIR}/${CURPOLICY}/

  if [ -f ${TEST_DIR}/variables.yaml ] ; then
    echo "    * copying ${TEST_DIR}/variables.yaml to ${TMPDIR}/${CURPOLICY} ..."
    cp ${TEST_DIR}/variables.yaml ${TMPDIR}/${CURPOLICY}/
  fi

  echo "    * append lines from ${TEST_DIR}/_resources.yaml..."
  # copy lines from ./tests/_resources after the line starting with 'items' and
  # append those to the copy of _base_resources. (leaving out the top 2 lines
  # which are basically "---")

  sed -n '/^items/,$p' "${TEST_DIR}/_resources.yaml" | tail -n +2 >>"${TARGET}"

  echo "    * use yq to explode files and write to ${TARGET}"
  yq_parse "${TARGET}"

  if [ "${1}" == "debug" ]; then
    echo "debug: print target:"
    cat -n ${TARGET}
    echo "debug: print kyverno-test.yaml:"
    yq_parse_debug1 ${TMPDIR}/${CURPOLICY}/kyverno-test.yaml
  fi

  echo "    * executing Kyverno tests in ${TMPDIR}/${CURPOLICY}"
  echo -n "    "
  # indent output for cleaner result
  if [ "${1}" == "debug" ]; then
    VERBOSE="-v3"
  else
    VERBOSE=""
  fi
  kyverno test ${VERBOSE} --detailed-results ${TMPDIR}/${CURPOLICY} | sed 's/^/    /'

  # get errorcode from PIPESTATUS array, to make sure it is not lost
  if [ ${PIPESTATUS[0]} -ne 0 ]; then
    OVERALLRESULT=ERROR
  fi

done

if [ "${1}" == "debug" ]; then
  tree ${TMPDIR}
fi

echo "cleaning up ${TMPDIR}"
rm -rf ${TMPDIR}

NOW=$(date)
DURATION=$(($(date +%s) - $STARTSECONDS))

echo "${NOW} finished ${0}; execution time ${DURATION} seconds"
echo "---"

if [ "${OVERALLRESULT}" == "ERROR" ]; then
  echo "!!!! Some tests were not succesful"
  exit 1
fi
